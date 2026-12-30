// SPDX-License-Identifier: GPL-2.0-only
// gaokun3-el2: Standalone ARM64 UEFI application that performs the complete
// EL1->EL2 Secure Launch and SC8280XP DSP preload boot chain for a single
// Linux boot attempt, without requiring global UEFI drivers or bootloader
// extraFiles.

#include "efi_min.h"
#include "initrd_lf2.h"
#include "pe_sections.h"
#include "pil_bridge.h"
#include "sl.h"
#include "sl_map.h"

static EFI_BOOT_SERVICES      *gBS;
static EFI_GET_MEMORY_MAP      gOrigGetMemoryMap;
static EFI_EXIT_BOOT_SERVICES  gOrigExitBootServices;
static bool                    gHooksInstalled;
static sl_map_t                gMap;
static sl_state_t              gSl;

static uint64_t current_el(void) {
    uint64_t el;
    __asm__ volatile("mrs %0, CurrentEL" : "=r"(el));
    return (el >> 2) & 3ULL;
}

static void con_puts(EFI_SYSTEM_TABLE *st, const CHAR16 *s) {
    if (st && st->ConOut && st->ConOut->OutputString) {
        st->ConOut->OutputString(st->ConOut, s);
    }
}

static bool guid_eq(const EFI_GUID *a, const EFI_GUID *b) {
    const uint8_t *pa = (const uint8_t *)a;
    const uint8_t *pb = (const uint8_t *)b;
    for (size_t i = 0; i < sizeof(EFI_GUID); ++i) {
        if (pa[i] != pb[i]) return false;
    }
    return true;
}

static void *find_config_table(EFI_SYSTEM_TABLE *st, const EFI_GUID *guid) {
    if (!st || !st->ConfigurationTable) return NULL;
    for (UINTN i = 0; i < st->NumberOfTableEntries; ++i) {
        if (guid_eq(&st->ConfigurationTable[i].VendorGuid, guid)) {
            return st->ConfigurationTable[i].VendorTable;
        }
    }
    return NULL;
}

// Extract the directory containing our EFI image from MEDIA_FILEPATH_DP and
// append "tcblaunch.exe" into @out (returns false if unavailable or too long).
static bool build_sibling_tcb_path(const void *dp, CHAR16 out[260]) {
    if (!dp) return false;
    const uint8_t *p = (const uint8_t *)dp;
    CHAR16 path[240];
    size_t used = 0;
    bool found = false;

    for (UINTN nodes = 0, walked = 0; nodes < 64U && walked + 4U <= 4096U; ++nodes) {
        uint8_t type = p[0];
        uint8_t subtype = p[1];
        uint16_t len = (uint16_t)p[2] | ((uint16_t)p[3] << 8);
        if (len < 4U || walked + len > 4096U) return false;
        if (type == EFI_DP_END_TYPE) break;
        if (type == EFI_DP_MEDIA_TYPE && subtype == EFI_DP_FILEPATH_SUBTYPE) {
            UINTN body = (UINTN)len - 4U;
            if (body < 2U || (body & 1U)) return false;
            const uint8_t *str = p + 4U;
            if (used > 0 && path[used - 1U] != u'\\') {
                if (used + 1U >= 240U) return false;
                path[used++] = u'\\';
            }
            for (UINTN off = 0; off + 2U <= body; off += 2U) {
                CHAR16 ch = (CHAR16)((uint16_t)str[off] | ((uint16_t)str[off + 1U] << 8));
                if (ch == 0U) break;
                if (used + 1U >= 240U) return false;
                path[used++] = (ch == u'/') ? u'\\' : ch;
                found = true;
            }
        }
        p += len;
        walked += len;
    }

    if (!found || used == 0U) return false;
    size_t last_sep = used;
    while (last_sep > 0U && path[last_sep - 1U] != u'\\') --last_sep;

    static const CHAR16 kName[] = u"tcblaunch.exe";
    const size_t nlen = (sizeof(kName) / sizeof(kName[0])) - 1U;
    size_t o = 0;
    if (last_sep == 0U || path[0] != u'\\') {
        out[o++] = u'\\';
    }
    for (size_t i = 0; i < last_sep; ++i) {
        if (o + nlen + 1U >= 260U) return false;
        out[o++] = path[i];
    }
    for (size_t i = 0; i <= nlen; ++i) {
        out[o++] = kName[i];
    }
    return true;
}

static EFI_STATUS read_tcb_from_handle(
    EFI_HANDLE dev_handle,
    const CHAR16 *const *paths,
    UINTN path_count,
    void **out_buf,
    UINTN *out_size
) {
    EFI_SIMPLE_FILE_SYSTEM_PROTOCOL *fs = NULL;
    if (EFI_ERROR(gBS->HandleProtocol(dev_handle, &gEfiSimpleFileSystemProtocolGuid, (void **)&fs)) ||
        !fs) {
        return EFI_NOT_FOUND;
    }

    EFI_FILE_PROTOCOL *root = NULL;
    if (EFI_ERROR(fs->OpenVolume(fs, &root)) || !root) {
        return EFI_NOT_FOUND;
    }

    EFI_FILE_PROTOCOL *file = NULL;
    EFI_STATUS status = EFI_NOT_FOUND;
    for (UINTN i = 0; i < path_count; ++i) {
        if (!paths[i]) continue;
        status = root->Open(root, &file, paths[i], EFI_FILE_MODE_READ, 0);
        if (!EFI_ERROR(status) && file) break;
    }
    root->Close(root);
    if (EFI_ERROR(status) || !file) return EFI_NOT_FOUND;

    UINTN info_sz = 600U;
    EFI_FILE_INFO *info = NULL;
    status = gBS->AllocatePool(EfiBootServicesData, info_sz, (void **)&info);
    if (EFI_ERROR(status) || !info) {
        file->Close(file);
        return EFI_OUT_OF_RESOURCES;
    }
    status = file->GetInfo(file, &gEfiFileInfoGuid, &info_sz, info);
    if (EFI_ERROR(status)) {
        gBS->FreePool(info);
        file->Close(file);
        return status;
    }
    UINTN file_sz = (UINTN)info->FileSize;
    gBS->FreePool(info);
    if (file_sz < 0x200U || file_sz > SL_TCB_MAX_BYTES) {
        file->Close(file);
        return EFI_LOAD_ERROR;
    }

    void *buf = NULL;
    status = gBS->AllocatePool(EfiBootServicesData, file_sz, &buf);
    if (EFI_ERROR(status) || !buf) {
        file->Close(file);
        return EFI_OUT_OF_RESOURCES;
    }
    UINTN rd = file_sz;
    status = file->Read(file, &rd, buf);
    file->Close(file);
    if (EFI_ERROR(status) || rd != file_sz) {
        gBS->FreePool(buf);
        return EFI_LOAD_ERROR;
    }
    *out_buf = buf;
    *out_size = file_sz;
    return EFI_SUCCESS;
}

// Locate tcblaunch.exe: prefer an explicit ESP override (sibling directory ->
// \EFI\gaokun3\tcblaunch.exe -> \tcblaunch.exe across FAT volumes), then fall
// back to the embedded .tcb PE section.
static EFI_STATUS load_tcblaunch(
    EFI_LOADED_IMAGE_PROTOCOL *self_li,
    const gk_pe_section_t *embedded_tcb,
    const void **out_buf,
    UINTN *out_size,
    bool *out_heap
) {
    static const CHAR16 kPathGaokun3[] = u"\\EFI\\gaokun3\\tcblaunch.exe";
    static const CHAR16 kPathRoot[]    = u"\\tcblaunch.exe";

    CHAR16 sibling[260];
    const CHAR16 *self_paths[3] = {
        build_sibling_tcb_path(self_li->FilePath, sibling) ? sibling : NULL,
        kPathGaokun3,
        kPathRoot,
    };

    void *heap_buf = NULL;
    UINTN heap_sz = 0;
    if (self_li->DeviceHandle) {
        EFI_STATUS st = read_tcb_from_handle(self_li->DeviceHandle, self_paths, 3U,
                                             &heap_buf, &heap_sz);
        if (!EFI_ERROR(st)) {
            *out_buf = heap_buf;
            *out_size = heap_sz;
            *out_heap = true;
            return EFI_SUCCESS;
        }
        // If an override file existed on ESP but was malformed, fail closed
        // instead of silently ignoring a broken test/override payload.
        if (st != EFI_NOT_FOUND) {
            return st;
        }
    }

    const CHAR16 *other_paths[2] = { kPathGaokun3, kPathRoot };
    UINTN count = 0;
    EFI_HANDLE *handles = NULL;
    if (gBS->LocateHandleBuffer &&
        !EFI_ERROR(gBS->LocateHandleBuffer(ByProtocol, &gEfiSimpleFileSystemProtocolGuid,
                                           NULL, &count, &handles)) &&
        handles) {
        EFI_STATUS scan_status = EFI_NOT_FOUND;
        for (UINTN i = 0; i < count; ++i) {
            if (handles[i] == self_li->DeviceHandle) continue;
            scan_status = read_tcb_from_handle(handles[i], other_paths, 2U, &heap_buf, &heap_sz);
            if (!EFI_ERROR(scan_status)) {
                gBS->FreePool(handles);
                *out_buf = heap_buf;
                *out_size = heap_sz;
                *out_heap = true;
                return EFI_SUCCESS;
            }
            if (scan_status != EFI_NOT_FOUND) {
                gBS->FreePool(handles);
                return scan_status;
            }
        }
        gBS->FreePool(handles);
    }

    if (embedded_tcb && embedded_tcb->data && embedded_tcb->size >= 0x200U) {
        *out_buf = embedded_tcb->data;
        *out_size = embedded_tcb->size;
        *out_heap = false;
        return EFI_SUCCESS;
    }

    return EFI_NOT_FOUND;
}

static EFI_STATUS reserve_map(void) {
    UINTN bytes = 0, key = 0, stride = 0;
    uint32_t version = 0;
    EFI_STATUS rc = gBS->GetMemoryMap(&bytes, NULL, &key, &stride, &version);
    if (rc != EFI_BUFFER_TOO_SMALL || !bytes || bytes > UINT64_MAX / 2U) {
        return EFI_OUT_OF_RESOURCES;
    }
    gMap.capacity = bytes < 32768U ? 65536U : 2U * bytes;
    gMap.bytes = 0;
    gMap.stride = 0;
    gMap.key = 0;
    return gBS->AllocatePool(EfiBootServicesData, gMap.capacity, (void **)&gMap.data);
}

static uint64_t flush_memory_regions(uint64_t sp) {
    uint64_t stack_end = 0;
    const uint32_t mask = (1U << EfiLoaderCode) | (1U << EfiLoaderData) |
                          (1U << EfiBootServicesCode) | (1U << EfiBootServicesData) |
                          (1U << EfiRuntimeServicesCode) | (1U << EfiRuntimeServicesData) |
                          (1U << EfiACPIReclaimMemory);
    for (UINTN off = 0; off < gMap.bytes; off += gMap.stride) {
        const EFI_MEMORY_DESCRIPTOR *d = (const EFI_MEMORY_DESCRIPTOR *)(gMap.data + off);
        if (d->Type > EfiACPIReclaimMemory || !((mask >> d->Type) & 1U) ||
            (d->Attribute & EFI_MEMORY_RP)) {
            continue;
        }
        uint64_t end = 0;
        if (!sl_region_end(d, &end)) return 0;
        if (d->PhysicalStart <= sp && sp < end) stack_end = end;
        sl_dcache_clean_invalidate((const void *)(uintptr_t)d->PhysicalStart,
                                   end - d->PhysicalStart);
    }
    return stack_end;
}

static EFI_STATUS EFIAPI hooked_get_memory_map(
    UINTN *MemoryMapSize,
    EFI_MEMORY_DESCRIPTOR *MemoryMap,
    UINTN *MapKey,
    UINTN *DescriptorSize,
    uint32_t *DescriptorVersion
) {
    EFI_STATUS status = gOrigGetMemoryMap(
        MemoryMapSize, MemoryMap, MapKey, DescriptorSize, DescriptorVersion
    );
    gMap.bytes = 0;
    if (EFI_ERROR(status)) return status;
    if (!MemoryMapSize || !DescriptorSize || !MapKey ||
        !sl_snapshot(&gMap, gBS, MemoryMap, *MemoryMapSize, *DescriptorSize, *MapKey)) {
        return EFI_OUT_OF_RESOURCES;
    }
    return status;
}

static EFI_STATUS EFIAPI hooked_exit_boot_services(EFI_HANDLE ImageHandle, UINTN MapKey) {
    if (!gMap.bytes || gMap.key != MapKey) {
        return EFI_INVALID_PARAMETER;
    }

    uint64_t sp;
    __asm__ volatile("mov %0, sp" : "=r"(sp));
    uint64_t fp = (uintptr_t)__builtin_frame_address(0);
    UINTN stack_bytes = sl_live_stack(sp, fp, flush_memory_regions(sp));
    if (!stack_bytes) {
        return EFI_LOAD_ERROR;
    }

    // Calling the firmware's ExitBootServices triggers EVT_SIGNAL_EXIT_BOOT_SERVICES,
    // including our late-TPL qebspil callback (pil_finish_all) right before boot
    // services end.
    EFI_STATUS status = gOrigExitBootServices(ImageHandle, MapKey);
    if (EFI_ERROR(status)) {
        return status;
    }

    if (current_el() == 2ULL) {
        return EFI_SUCCESS;
    }

    if (sl_smc(&gSl, SL_CMD_PREPARE) != 0ULL) {
        for (;;) {
            __asm__ volatile("wfe");
        }
    }

    if (sl_setjmp(&g_sl_jmp_buf) == 0) {
        sl_dcache_clean_invalidate((const void *)(uintptr_t)sp, stack_bytes);
        sl_dcache_clean_invalidate(&g_sl_jmp_buf, sizeof(g_sl_jmp_buf));
        // CRITICAL: Never access or flush gSl.tz_data / gSl.tcb_buf after
        // SL_CMD_PREPARE; QHEE unmaps both from HLOS Stage-2 page tables.
        (void)sl_smc(&gSl, SL_CMD_LAUNCH);
        for (;;) {
            __asm__ volatile("wfe");
        }
    }

    if (current_el() != 2ULL) {
        for (;;) {
            __asm__ volatile("wfe");
        }
    }
    return EFI_SUCCESS;
}

static EFI_STATUS install_hooks(void) {
    uint32_t old_crc = gBS->Hdr.CRC32;
    gOrigGetMemoryMap = gBS->GetMemoryMap;
    gOrigExitBootServices = gBS->ExitBootServices;
    gBS->GetMemoryMap = hooked_get_memory_map;
    gBS->ExitBootServices = hooked_exit_boot_services;
    gBS->Hdr.CRC32 = 0;
    if (!gBS->CalculateCrc32 ||
        EFI_ERROR(gBS->CalculateCrc32(gBS, gBS->Hdr.HeaderSize, &gBS->Hdr.CRC32))) {
        gBS->GetMemoryMap = gOrigGetMemoryMap;
        gBS->ExitBootServices = gOrigExitBootServices;
        gBS->Hdr.CRC32 = old_crc;
        return EFI_LOAD_ERROR;
    }
    gHooksInstalled = true;
    return EFI_SUCCESS;
}

static void uninstall_hooks(void) {
    if (!gHooksInstalled || !gBS) return;
    gBS->GetMemoryMap = gOrigGetMemoryMap;
    gBS->ExitBootServices = gOrigExitBootServices;
    gBS->Hdr.CRC32 = 0;
    if (gBS->CalculateCrc32) {
        (void)gBS->CalculateCrc32(gBS, gBS->Hdr.HeaderSize, &gBS->Hdr.CRC32);
    }
    gHooksInstalled = false;
}

static bool has_printable_kernel_options(const void *opts, uint32_t bytes, bool has_embedded_cmdline) {
    if (!opts || bytes < 2U || (bytes & 1U)) return false;
    const CHAR16 *s = (const CHAR16 *)opts;
    UINTN n = bytes / 2U;
    while (n > 0U && s[n - 1U] == 0U) --n;
    if (n == 0U) return false;

    bool saw_non_space = false;
    bool saw_equals = false;
    for (UINTN i = 0; i < n; ++i) {
        CHAR16 ch = s[i];
        if (ch < 0x20U || ch >= 0x7FU) return false;
        if (ch != u' ') saw_non_space = true;
        if (ch == u'=') saw_equals = true;
    }
    if (!saw_non_space) return false;
    // When standalone .cmdline is embedded, ignore firmware-supplied bare image
    // names that contain no key=value kernel parameters.
    if (has_embedded_cmdline && !saw_equals) return false;
    return true;
}

static EFI_STATUS ascii_to_utf16_pool(const uint8_t *src, uint32_t len,
                                      CHAR16 **out_buf, uint32_t *out_bytes) {
    while (len > 0U && (src[len - 1U] == 0U || src[len - 1U] == '\n' || src[len - 1U] == '\r')) {
        --len;
    }
    if (len == 0U || len > 16384U) return EFI_INVALID_PARAMETER;
    uint32_t bytes = (len + 1U) * (uint32_t)sizeof(CHAR16);
    CHAR16 *dst = NULL;
    EFI_STATUS status = gBS->AllocatePool(EfiLoaderData, bytes, (void **)&dst);
    if (EFI_ERROR(status) || !dst) return EFI_OUT_OF_RESOURCES;
    for (uint32_t i = 0; i < len; ++i) {
        uint8_t c = src[i];
        dst[i] = (c >= 0x20U && c < 0x7FU) ? (CHAR16)c : u' ';
    }
    dst[len] = 0;
    *out_buf = dst;
    *out_bytes = bytes;
    return EFI_SUCCESS;
}

EFI_STATUS EFIAPI EfiMain(EFI_HANDLE ImageHandle, EFI_SYSTEM_TABLE *SystemTable) {
    if (!SystemTable || !SystemTable->BootServices) {
        return EFI_INVALID_PARAMETER;
    }
    gBS = SystemTable->BootServices;

    EFI_LOADED_IMAGE_PROTOCOL *self_li = NULL;
    EFI_STATUS status = gBS->HandleProtocol(
        ImageHandle, &gEfiLoadedImageProtocolGuid, (void **)&self_li
    );
    if (EFI_ERROR(status) || !self_li || !self_li->ImageBase || !self_li->ImageSize) {
        con_puts(SystemTable, u"gaokun3-el2: failed to query LoadedImageProtocol\r\n");
        return EFI_LOAD_ERROR;
    }

    gk_pe_section_t linux_sec = {0};
    if (!gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".linux", &linux_sec)) {
        con_puts(SystemTable, u"gaokun3-el2: missing embedded .linux kernel section\r\n");
        return EFI_LOAD_ERROR;
    }

    gk_pe_section_t tcb_sec = {0}, dtb_sec = {0}, initrd_sec = {0}, cmdline_sec = {0};
    gk_pe_section_t adsp_sec = {0}, cdsp_sec = {0}, slpi_sec = {0};
    bool has_tcb     = gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".tcb", &tcb_sec);
    bool has_dtb     = gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".dtb", &dtb_sec);
    bool has_initrd  = gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".initrd", &initrd_sec);
    bool has_cmdline = gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".cmdline", &cmdline_sec);
    (void)gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".qadsp", &adsp_sec);
    (void)gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".qcdsp", &cdsp_sec);
    (void)gk_pe_find_section(self_li->ImageBase, self_li->ImageSize, ".qslpi", &slpi_sec);

    bool need_sl = (current_el() != 2ULL);
    void *dtb_copy = NULL;
    bool installed_dtb = false;
    gk_initrd_lf2_t lf2_state = {0};
    CHAR16 *cmdline_utf16 = NULL;
    EFI_HANDLE kernel_handle = NULL;

    // 1. Ensure an EL2 DTB is installed (prefer bootloader-supplied FDT, else embedded .dtb).
    void *active_dtb = find_config_table(SystemTable, &gEfiDtbTableGuid);
    if (!active_dtb && has_dtb) {
        status = gBS->AllocatePool(EfiACPIReclaimMemory, dtb_sec.size, &dtb_copy);
        if (EFI_ERROR(status) || !dtb_copy) {
            con_puts(SystemTable, u"gaokun3-el2: out of memory for embedded DTB\r\n");
            return EFI_OUT_OF_RESOURCES;
        }
        gBS->CopyMem(dtb_copy, dtb_sec.data, dtb_sec.size);
        status = gBS->InstallConfigurationTable(&gEfiDtbTableGuid, dtb_copy);
        if (EFI_ERROR(status)) {
            gBS->FreePool(dtb_copy);
            con_puts(SystemTable, u"gaokun3-el2: failed to install embedded DTB\r\n");
            return status;
        }
        active_dtb = dtb_copy;
        installed_dtb = true;
    }

    if (!active_dtb || !gk_fdt_is_el2(active_dtb)) {
        con_puts(SystemTable, u"gaokun3-el2: missing or non-EL2 device tree; aborting EL2 boot\r\n");
        status = EFI_UNSUPPORTED;
        goto cleanup;
    }

    // 2. Prepare Secure Launch if currently running at EL1.
    if (need_sl) {
        const void *tcb_raw = NULL;
        UINTN tcb_sz = 0;
        bool tcb_heap = false;
        status = load_tcblaunch(self_li, has_tcb ? &tcb_sec : NULL, &tcb_raw, &tcb_sz, &tcb_heap);
        if (EFI_ERROR(status)) {
            con_puts(SystemTable,
                     u"gaokun3-el2: tcblaunch.exe not found or invalid (check \\EFI\\gaokun3\\tcblaunch.exe)\r\n");
            goto cleanup;
        }
        status = sl_create_data(gBS, tcb_raw, tcb_sz, &gSl);
        if (tcb_heap) gBS->FreePool((void *)tcb_raw);
        if (EFI_ERROR(status)) {
            con_puts(SystemTable, u"gaokun3-el2: failed to prepare Secure Launch data\r\n");
            goto cleanup;
        }
        if (sl_smc(&gSl, SL_CMD_IS_AVAILABLE) != 0ULL) {
            con_puts(SystemTable, u"gaokun3-el2: QHEE rejected SL_CMD_IS_AVAILABLE\r\n");
            status = EFI_UNSUPPORTED;
            goto cleanup;
        }
        status = reserve_map();
        if (EFI_ERROR(status) || !gMap.data) {
            con_puts(SystemTable, u"gaokun3-el2: failed to allocate memory map snapshot\r\n");
            status = EFI_OUT_OF_RESOURCES;
            goto cleanup;
        }
    }

    // 3. Prepare SC8280XP remoteproc PIL preload (ADSP/SLPI/NSP0) for late EBS.
    gk_embedded_fws_t emb_fws = {
        .adsp_data = adsp_sec.data,
        .adsp_size = adsp_sec.size,
        .cdsp_data = cdsp_sec.data,
        .cdsp_size = cdsp_sec.size,
        .slpi_data = slpi_sec.data,
        .slpi_size = slpi_sec.size,
    };
    uint32_t pil_count = 0;
    status = gk_pil_prepare_from_dtb(ImageHandle, SystemTable, active_dtb, &emb_fws, &pil_count);
    if (EFI_ERROR(status)) {
        con_puts(SystemTable, u"gaokun3-el2: remoteproc PIL preparation failed\r\n");
        goto cleanup;
    }

    // 4. Install temporary LoadFile2 for embedded .initrd if bootloader did not supply one.
    if (has_initrd) {
        status = gk_initrd_lf2_install(gBS, initrd_sec.data, initrd_sec.size, &lf2_state);
        if (EFI_ERROR(status)) {
            con_puts(SystemTable, u"gaokun3-el2: failed to register embedded initrd\r\n");
            goto cleanup;
        }
    }

    // 5. Load embedded Linux ARM64 EFI stub kernel image.
    status = gBS->LoadImage(false, ImageHandle, NULL,
                            (void *)linux_sec.data, linux_sec.size, &kernel_handle);
    if (EFI_ERROR(status) || !kernel_handle) {
        con_puts(SystemTable, u"gaokun3-el2: LoadImage failed for embedded Linux kernel\r\n");
        goto cleanup;
    }

    EFI_LOADED_IMAGE_PROTOCOL *kernel_li = NULL;
    status = gBS->HandleProtocol(kernel_handle, &gEfiLoadedImageProtocolGuid, (void **)&kernel_li);
    if (EFI_ERROR(status) || !kernel_li) {
        con_puts(SystemTable, u"gaokun3-el2: failed to query kernel LoadedImageProtocol\r\n");
        goto cleanup;
    }
    kernel_li->DeviceHandle = self_li->DeviceHandle;

    if (has_printable_kernel_options(self_li->LoadOptions, self_li->LoadOptionsSize, has_cmdline)) {
        kernel_li->LoadOptions = self_li->LoadOptions;
        kernel_li->LoadOptionsSize = self_li->LoadOptionsSize;
    } else if (has_cmdline) {
        uint32_t cmd_bytes = 0;
        status = ascii_to_utf16_pool(cmdline_sec.data, cmdline_sec.size, &cmdline_utf16, &cmd_bytes);
        if (EFI_ERROR(status)) {
            con_puts(SystemTable, u"gaokun3-el2: invalid embedded .cmdline\r\n");
            goto cleanup;
        }
        kernel_li->LoadOptions = cmdline_utf16;
        kernel_li->LoadOptionsSize = cmd_bytes;
    }

    // 6. Arm single-shot GetMemoryMap + ExitBootServices hooks right before StartImage.
    if (need_sl) {
        status = install_hooks();
        if (EFI_ERROR(status)) {
            con_puts(SystemTable, u"gaokun3-el2: failed to install ExitBootServices hook\r\n");
            goto cleanup;
        }
    }

    // 7. Transfer control to Linux EFI stub. On success this never returns.
    status = gBS->StartImage(kernel_handle, NULL, NULL);

cleanup:
    uninstall_hooks();
    if (kernel_handle && gBS->UnloadImage) {
        (void)gBS->UnloadImage(kernel_handle);
    }
    if (cmdline_utf16) {
        gBS->FreePool(cmdline_utf16);
    }
    gk_initrd_lf2_uninstall(gBS, &lf2_state);
    gk_pil_cleanup();
    if (gMap.data) {
        gBS->FreePool(gMap.data);
        gMap.data = NULL;
        gMap.bytes = 0;
    }
    if (gSl.ready) {
        sl_free_data(gBS, &gSl);
    }
    if (installed_dtb) {
        (void)gBS->InstallConfigurationTable(&gEfiDtbTableGuid, NULL);
        if (dtb_copy) gBS->FreePool(dtb_copy);
    }
    if (EFI_ERROR(status) && gBS->Stall) {
        gBS->Stall(3U * 1000U * 1000U);
    }
    return status;
}
