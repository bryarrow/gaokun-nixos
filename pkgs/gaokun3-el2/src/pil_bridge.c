// SPDX-License-Identifier: GPL-2.0-only
// SC8280XP remoteproc PIL preloader bridge combining stephan-gh/qebspil core
// SCM/PIL logic with gaokun3/macos reserved-memory validation and embedded
// firmware fallback.

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include <efi.h>
#include <efilib.h>
#include <libfdt.h>

#include "qebspil.h"
#include "external/lkfdt.h"
#include "pil_map.h"
#include "pil_bridge.h"

#undef CopyMem

#define GK_MAX_SLOTS        4U
#define GK_FW_PATH_MAX      260U
#define GK_METADATA_PAGES   4U

EFI_BOOT_SERVICES *BS;
EFI_LOADED_IMAGE_PROTOCOL *LoadedImage;

static EFI_GUID kLoadedImageGuid = EFI_LOADED_IMAGE_PROTOCOL_GUID;
static EFI_GUID kSimpleFsGuid    = EFI_SIMPLE_FILE_SYSTEM_PROTOCOL_GUID;
static EFI_GUID kFileInfoGuid    = EFI_FILE_INFO_ID;

static EFI_EVENT g_ebs_event;
static struct pil *g_slots[GK_MAX_SLOTS];
static BOOLEAN g_slot_heap_fw[GK_MAX_SLOTS];
static UINTN g_slot_count;
static BOOLEAN g_scm_ready;
static BOOLEAN g_pil_finished;

// Minimal freestanding shims required by qebspil and libfdt under COFF/PE build.
EFI_STATUS LibLocateProtocol(EFI_GUID *guid, VOID **out) {
    return BS->LocateProtocol(guid, NULL, out);
}

UINTN Print(const CHAR16 *fmt, ...) {
    (void)fmt;
    return 0;
}

VOID CopyMem_1(VOID *dest, VOID *src, UINTN bytes) {
    BS->CopyMem(dest, src, bytes);
}

VOID ZeroMem(VOID *dest, UINTN bytes) {
    BS->SetMem(dest, bytes, 0);
}

INTN CompareMem(const VOID *left, const VOID *right, UINTN size) {
    const UINT8 *l = (const UINT8 *)left;
    const UINT8 *r = (const UINT8 *)right;
    while (size--) {
        int diff = (int)*l++ - (int)*r++;
        if (diff) return diff;
    }
    return 0;
}

BOOLEAN EFIAPI IsZeroGuid(const EFI_GUID *id) {
    static const EFI_GUID zero;
    return CompareMem(id, &zero, sizeof(zero)) == 0;
}

void *memcpy(void *dest, const void *src, size_t n) {
    BS->CopyMem(dest, (void *)src, (UINTN)n);
    return dest;
}

void *memmove(void *dest, const void *src, size_t n) {
    uint8_t *d = (uint8_t *)dest;
    const uint8_t *s = (const uint8_t *)src;
    if (d == s || n == 0) return dest;
    if (d < s) {
        for (size_t i = 0; i < n; ++i) d[i] = s[i];
    } else {
        for (size_t i = n; i > 0; --i) d[i - 1] = s[i - 1];
    }
    return dest;
}

void *memset(void *dest, int ch, size_t n) {
    BS->SetMem(dest, (UINTN)n, (UINT8)ch);
    return dest;
}

int memcmp(const void *a, const void *b, size_t n) {
    return (int)CompareMem(a, b, (UINTN)n);
}

void *memchr(const void *s, int c, size_t n) {
    const uint8_t *p = (const uint8_t *)s;
    uint8_t target = (uint8_t)c;
    for (size_t i = 0; i < n; ++i) {
        if (p[i] == target) return (void *)(p + i);
    }
    return NULL;
}

size_t strlen(const char *s) {
    size_t n = 0;
    while (s[n]) ++n;
    return n;
}

size_t strnlen(const char *s, size_t maxlen) {
    size_t n = 0;
    while (n < maxlen && s[n]) ++n;
    return n;
}

int strcmp(const char *a, const char *b) {
    while (*a && *a == *b) {
        ++a;
        ++b;
    }
    return (int)(uint8_t)*a - (int)(uint8_t)*b;
}

int strncmp(const char *a, const char *b, size_t n) {
    for (size_t i = 0; i < n; ++i) {
        if (a[i] != b[i] || a[i] == '\0') {
            return (int)(uint8_t)a[i] - (int)(uint8_t)b[i];
        }
    }
    return 0;
}

char *strchr(const char *s, int c) {
    char target = (char)c;
    for (; *s; ++s) {
        if (*s == target) return (char *)s;
    }
    return target == '\0' ? (char *)s : NULL;
}

char *strrchr(const char *s, int c) {
    char target = (char)c;
    const char *last = NULL;
    for (; *s; ++s) {
        if (*s == target) last = s;
    }
    if (target == '\0') return (char *)s;
    return (char *)last;
}

// Inline minimal subset of lkfdt helpers used for read-only DTB traversal.
int lkfdt_prop_strneq(const void *fdt, int node, const char *prop, const char *cmp) {
    int len = 0;
    const char *val = fdt_getprop(fdt, node, prop, &len);
    if (!val) return len;
    if (len <= 0 || val[len - 1] != '\0') return 1;
    return strcmp(val, cmp) == 0 ? 0 : 1;
}

bool lkfdt_node_is_available(const void *fdt, int node) {
    int len = 0;
    const char *status = fdt_getprop(fdt, node, "status", &len);
    if (!status) return true;
    if (len <= 0 || status[len - 1] != '\0') return false;
    return strcmp(status, "okay") == 0 || strcmp(status, "ok") == 0;
}

static int fdt_cells(const void *fdt, int node, const char *prop, int fallback) {
    int len = 0;
    const fdt32_t *val = fdt_getprop(fdt, node, prop, &len);
    if (!val || len != 4) return fallback;
    uint32_t cells = fdt32_to_cpu(*val);
    if (cells > 2) return -FDT_ERR_BADNCELLS;
    return (int)cells;
}

int lkfdt_get_reg(const void *fdt, int parent, int node, uint32_t *addr, uint32_t *size) {
    int ac = fdt_cells(fdt, parent, "#address-cells", 2);
    int sc = fdt_cells(fdt, parent, "#size-cells", 1);
    if (ac < 1 || sc < 0) return -FDT_ERR_BADNCELLS;
    int len = 0;
    const fdt32_t *reg = fdt_getprop(fdt, node, "reg", &len);
    if (!reg || len < (ac + sc) * 4) return -FDT_ERR_NOTFOUND;
    uint64_t a = 0;
    for (int i = 0; i < ac; ++i) a = (a << 32) | fdt32_to_cpu(reg[i]);
    uint64_t s = 0;
    for (int i = 0; i < sc; ++i) s = (s << 32) | fdt32_to_cpu(reg[ac + i]);
    if (a > 0xFFFFFFFFULL || s > 0xFFFFFFFFULL) return -FDT_ERR_BADVALUE;
    if (addr) *addr = (uint32_t)a;
    if (size) *size = (uint32_t)s;
    return 0;
}

int lkfdt_u32list_get(const void *fdt, int node, const char *prop, int idx, uint32_t *val) {
    if (idx < 0 || !val) return -FDT_ERR_BADVALUE;
    int len = 0;
    const fdt32_t *list = fdt_getprop(fdt, node, prop, &len);
    if (!list) return len;
    if (len < (idx + 1) * 4) return -FDT_ERR_NOTFOUND;
    *val = fdt32_to_cpu(list[idx]);
    return 0;
}

int lkfdt_subnode_offset_by_phandle(const void *fdt, int parent, uint32_t phandle) {
    int sub;
    fdt_for_each_subnode(sub, fdt, parent) {
        if (fdt_get_phandle(fdt, sub) == phandle) return sub;
    }
    return -FDT_ERR_NOTFOUND;
}

bool gk_fdt_is_el2(const void *dtb) {
    if (!dtb || fdt_check_header(dtb) != 0) {
        return false;
    }

    int off = fdt_node_offset_by_compatible(dtb, -1, "qcom,adreno");
    if (off >= 0) {
        int zap = fdt_subnode_offset(dtb, off, "zap-shader");
        if (zap >= 0 && lkfdt_prop_strneq(dtb, zap, "status", "disabled") == 0) {
            return true;
        }
    }

    int node = -1;
    while ((node = fdt_next_node(dtb, node, NULL)) >= 0) {
        const char *name = fdt_get_name(dtb, node, NULL);
        if (!name || strncmp(name, "remoteproc", 10) != 0) continue;
        if (!lkfdt_node_is_available(dtb, node)) continue;
        if (fdt_getprop(dtb, node, "qcom,broken-reset", NULL) != NULL) {
            return true;
        }
    }

    return false;
}

static BOOLEAN check_region_reserved(UINT32 base, UINT32 span) {
    UINTN size = 0, key = 0, stride = 0;
    UINT32 version = 0;
    EFI_MEMORY_DESCRIPTOR *map = NULL;
    if (BS->GetMemoryMap(&size, NULL, &key, &stride, &version) != EFI_BUFFER_TOO_SMALL ||
        !size || size > (1U << 20)) {
        return FALSE;
    }
    size += 4096U;
    if (EFI_ERROR(BS->AllocatePool(EfiLoaderData, size, (VOID **)&map)) || !map) {
        return FALSE;
    }
    EFI_STATUS rc = BS->GetMemoryMap(&size, map, &key, &stride, &version);
    BOOLEAN ok = !EFI_ERROR(rc) && version == EFI_MEMORY_DESCRIPTOR_VERSION &&
                 gk_region_reserved(map, (size_t)size, (size_t)stride, base, span) != 0;
    BS->FreePool(map);
    return ok;
}

static BOOLEAN convert_fw_path(CHAR16 out[GK_FW_PATH_MAX], const char *fw_name) {
    static const CHAR16 prefix[] = u"\\firmware\\";
    const UINTN plen = ARRAY_SIZE(prefix) - 1U;
    if (!fw_name || !*fw_name || *fw_name == '/' || *fw_name == '\\' || *fw_name == '.') {
        return FALSE;
    }
    for (UINTN i = 0; i < plen; ++i) out[i] = prefix[i];
    UINTN o = plen;
    for (UINTN i = 0; fw_name[i] != '\0'; ++i) {
        unsigned char ch = (unsigned char)fw_name[i];
        if (ch < 0x20U || ch >= 0x7FU) return FALSE;
        if (o + 1U >= GK_FW_PATH_MAX) return FALSE;
        out[o++] = (ch == '/') ? u'\\' : (CHAR16)ch;
    }
    out[o] = 0;
    return TRUE;
}

static EFI_STATUS read_fw_from_handle(EFI_HANDLE dev_handle, const CHAR16 *path,
                                      VOID **out_buf, UINTN *out_size) {
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs = NULL;
    EFI_STATUS status = BS->HandleProtocol(dev_handle, &kSimpleFsGuid, (VOID **)&fs);
    if (EFI_ERROR(status) || !fs) return EFI_NOT_FOUND;

    EFI_FILE_PROTOCOL *root = NULL;
    status = fs->OpenVolume(fs, &root);
    if (EFI_ERROR(status) || !root) return EFI_NOT_FOUND;

    EFI_FILE_PROTOCOL *file = NULL;
    status = root->Open(root, &file, (CHAR16 *)path, EFI_FILE_MODE_READ, 0);
    root->Close(root);
    if (EFI_ERROR(status) || !file) return EFI_NOT_FOUND;

    UINTN info_sz = 600U;
    EFI_FILE_INFO *info = NULL;
    status = BS->AllocatePool(EfiBootServicesData, info_sz, (VOID **)&info);
    if (EFI_ERROR(status) || !info) {
        file->Close(file);
        return EFI_OUT_OF_RESOURCES;
    }
    status = file->GetInfo(file, &kFileInfoGuid, &info_sz, info);
    if (EFI_ERROR(status)) {
        BS->FreePool(info);
        file->Close(file);
        return status;
    }
    UINTN fsz = (UINTN)info->FileSize;
    BS->FreePool(info);
    if (fsz < 52U || fsz > (64U << 20)) {
        file->Close(file);
        return EFI_LOAD_ERROR;
    }

    VOID *buf = NULL;
    status = BS->AllocatePool(EfiLoaderData, fsz, &buf);
    if (EFI_ERROR(status) || !buf) {
        file->Close(file);
        return EFI_OUT_OF_RESOURCES;
    }
    UINTN rd = fsz;
    status = file->Read(file, &rd, buf);
    file->Close(file);
    if (EFI_ERROR(status) || rd != fsz) {
        BS->FreePool(buf);
        return EFI_LOAD_ERROR;
    }
    *out_buf = buf;
    *out_size = fsz;
    return EFI_SUCCESS;
}

static EFI_STATUS try_load_esp_firmware(const char *fw_name, VOID **out_buf, UINTN *out_size) {
    CHAR16 path[GK_FW_PATH_MAX];
    if (!convert_fw_path(path, fw_name)) {
        return EFI_INVALID_PARAMETER;
    }
    if (LoadedImage && LoadedImage->DeviceHandle) {
        if (!EFI_ERROR(read_fw_from_handle(LoadedImage->DeviceHandle, path, out_buf, out_size))) {
            return EFI_SUCCESS;
        }
    }
    UINTN count = 0;
    EFI_HANDLE *handles = NULL;
    if (EFI_ERROR(BS->LocateHandleBuffer(ByProtocol, &kSimpleFsGuid, NULL, &count, &handles)) ||
        !handles) {
        return EFI_NOT_FOUND;
    }
    EFI_STATUS found = EFI_NOT_FOUND;
    for (UINTN i = 0; i < count; ++i) {
        if (LoadedImage && handles[i] == LoadedImage->DeviceHandle) continue;
        if (!EFI_ERROR(read_fw_from_handle(handles[i], path, out_buf, out_size))) {
            found = EFI_SUCCESS;
            break;
        }
    }
    BS->FreePool(handles);
    return found;
}

static BOOLEAN lookup_embedded_fw(const gk_embedded_fws_t *emb, const char *compatible,
                                  const uint8_t **data, uint32_t *size) {
    if (!emb || !compatible) return FALSE;
    if (strcmp(compatible, "qcom,sc8280xp-adsp-pas") == 0 && emb->adsp_data && emb->adsp_size) {
        *data = emb->adsp_data;
        *size = emb->adsp_size;
        return TRUE;
    }
    if (strcmp(compatible, "qcom,sc8280xp-nsp0-pas") == 0 && emb->cdsp_data && emb->cdsp_size) {
        *data = emb->cdsp_data;
        *size = emb->cdsp_size;
        return TRUE;
    }
    if (strcmp(compatible, "qcom,sc8280xp-slpi-pas") == 0 && emb->slpi_data && emb->slpi_size) {
        *data = emb->slpi_data;
        *size = emb->slpi_size;
        return TRUE;
    }
    return FALSE;
}

static const struct pil_type *find_pil_type_in_node(const void *dtb, int node) {
    int len = 0;
    const char *compat = fdt_getprop(dtb, node, "compatible", &len);
    if (!compat || len <= 0 || compat[len - 1] != '\0') return NULL;
    const char *end = compat + len;
    for (; compat < end; compat += strlen(compat) + 1U) {
        const struct pil_type *t = pil_types_find(compat);
        if (t) return t;
    }
    return NULL;
}

static void release_single_slot(struct pil *slot, BOOLEAN heap_fw) {
    if (!slot) return;
    if (heap_fw && slot->fw[PIL_MAIN].elf_data) {
        BS->FreePool(slot->fw[PIL_MAIN].elf_data);
    }
    if (slot->fw[PIL_MAIN].metadata) {
        BS->FreePages(slot->fw[PIL_MAIN].metadata, GK_METADATA_PAGES);
    }
    ZeroMem(slot, sizeof(*slot));
}

static EFI_STATUS gk_pil_late_ebs(void) {
    if (g_pil_finished) return EFI_ALREADY_STARTED;
    g_pil_finished = TRUE;
    // Start prepared remoteprocs without upstream qebspil's inverted 500s Stall bug.
    return pil_finish_all();
}

void gk_pil_cleanup(void) {
    if (g_ebs_event && BS) {
        BS->CloseEvent(g_ebs_event);
        g_ebs_event = NULL;
    }
    for (UINTN i = g_slot_count; i > 0; --i) {
        release_single_slot(g_slots[i - 1U], g_slot_heap_fw[i - 1U]);
        g_slots[i - 1U] = NULL;
        g_slot_heap_fw[i - 1U] = FALSE;
    }
    g_slot_count = 0;
    g_scm_ready = FALSE;
    g_pil_finished = FALSE;
}

uint64_t gk_pil_prepare_from_dtb(
    void *image_handle,
    void *system_table,
    const void *dtb,
    const gk_embedded_fws_t *embedded,
    uint32_t *out_prepared_count
) {
    EFI_SYSTEM_TABLE *st = (EFI_SYSTEM_TABLE *)system_table;
    if (!st || !st->BootServices || !dtb || fdt_check_header(dtb) != 0) {
        return EFI_INVALID_PARAMETER;
    }
    BS = st->BootServices;
    LoadedImage = NULL;
    g_ebs_event = NULL;
    g_slot_count = 0;
    g_scm_ready = FALSE;
    g_pil_finished = FALSE;
    if (out_prepared_count) *out_prepared_count = 0;

    if (EFI_ERROR(BS->HandleProtocol((EFI_HANDLE)image_handle, &kLoadedImageGuid,
                                     (VOID **)&LoadedImage))) {
        return EFI_INVALID_PARAMETER;
    }

    int rmem = fdt_path_offset(dtb, "/reserved-memory");
    if (rmem < 0) {
        return EFI_NOT_FOUND;
    }

    int node = -1;
    while ((node = fdt_next_node(dtb, node, NULL)) >= 0) {
        const char *name = fdt_get_name(dtb, node, NULL);
        if (!name || strncmp(name, "remoteproc", 10) != 0) continue;
        if (!lkfdt_node_is_available(dtb, node)) continue;
        if (!fdt_getprop(dtb, node, "qcom,broken-reset", NULL)) continue;

        const struct pil_type *type = find_pil_type_in_node(dtb, node);
        if (!type || !type->id[PIL_MAIN].full || type->id[PIL_DTB].full) continue;
        if (g_slot_count >= GK_MAX_SLOTS) continue;

        uint32_t mem_phandle = 0;
        if (lkfdt_u32list_get(dtb, node, "memory-region", 0, &mem_phandle) != 0) continue;
        int mem_node = lkfdt_subnode_offset_by_phandle(dtb, rmem, mem_phandle);
        if (mem_node < 0 || !lkfdt_node_is_available(dtb, mem_node)) continue;

        uint32_t mem_addr = 0, mem_size = 0;
        if (lkfdt_get_reg(dtb, rmem, mem_node, &mem_addr, &mem_size) != 0) continue;
        if (!gk_pil_region_known(mem_addr, mem_size)) continue;
        if (!check_region_reserved(mem_addr, mem_size)) continue;

        const char *fw_name = fdt_stringlist_get(dtb, node, "firmware-name", 0, NULL);
        if (!fw_name) continue;

        VOID *fw_data = NULL;
        UINTN fw_size = 0;
        BOOLEAN heap_fw = FALSE;
        if (!EFI_ERROR(try_load_esp_firmware(fw_name, &fw_data, &fw_size))) {
            heap_fw = TRUE;
        } else {
            const uint8_t *emb_data = NULL;
            uint32_t emb_size = 0;
            if (!lookup_embedded_fw(embedded, type->compatible, &emb_data, &emb_size)) {
                continue;
            }
            fw_data = (VOID *)emb_data;
            fw_size = (UINTN)emb_size;
        }

        if (!g_scm_ready) {
            if (EFI_ERROR(scm_init())) {
                if (heap_fw) BS->FreePool(fw_data);
                gk_pil_cleanup();
                return EFI_UNSUPPORTED;
            }
            g_scm_ready = TRUE;
        }

        struct pil *slot = pil_alloc(type);
        if (!slot) {
            if (heap_fw) BS->FreePool(fw_data);
            continue;
        }

        struct pil_fw *fw = &slot->fw[PIL_MAIN];
        fw->mem_addr = mem_addr;
        fw->mem_size = mem_size;
        fw->elf_data = fw_data;
        fw->elf_size = fw_size;

        if (EFI_ERROR(fw_check(fw))) {
            release_single_slot(slot, heap_fw);
            continue;
        }
        if (EFI_ERROR(BS->AllocatePages(AllocateAnyPages, EfiLoaderData,
                                        GK_METADATA_PAGES, &fw->metadata))) {
            release_single_slot(slot, heap_fw);
            continue;
        }
        ZeroMem((VOID *)fw->metadata, GK_METADATA_PAGES * EFI_PAGE_SIZE);

        if (EFI_ERROR(pil_prepare(slot))) {
            release_single_slot(slot, heap_fw);
            continue;
        }

        g_slots[g_slot_count] = slot;
        g_slot_heap_fw[g_slot_count] = heap_fw;
        ++g_slot_count;
    }

    if (g_slot_count > 0) {
        EFI_STATUS status = event_register_late_ebs_callback(&g_ebs_event, gk_pil_late_ebs);
        if (EFI_ERROR(status)) {
            gk_pil_cleanup();
            return status;
        }
    }

    if (out_prepared_count) {
        *out_prepared_count = (uint32_t)g_slot_count;
    }
    return EFI_SUCCESS;
}
