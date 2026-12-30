// SPDX-License-Identifier: BSD-3-Clause
// Qualcomm Secure Launch descriptor construction & SMC transport.
// Derived from TravMurav/slbounce and gaokun3/macos efi/slbounce/sl.c (BSD-3-Clause).

#include "sl.h"
#include "sl_image.h"

sl_jmp_buf_t g_sl_jmp_buf;
// Keep a relocated pointer in .data so lld-link always emits a non-empty .reloc
// directory for UEFI PeCoffLoaderRelocateImage.
void *g_sl_reloc_anchor = &g_sl_jmp_buf;

static uint64_t dcache_line_size(void) {
    uint64_t ctr;
    __asm__ volatile("mrs %0, ctr_el0" : "=r"(ctr));
    uint64_t dminline = (ctr >> 16) & 0xFULL;
    return 4ULL << dminline;
}

void sl_dcache_clean_invalidate(const void *addr, UINTN size) {
    if (!addr || size == 0) {
        return;
    }
    uint64_t line = dcache_line_size();
    uint64_t start = (uint64_t)(uintptr_t)addr & ~(line - 1ULL);
    uint64_t end = ((uint64_t)(uintptr_t)addr + size + line - 1ULL) & ~(line - 1ULL);
    for (uint64_t p = start; p < end; p += line) {
        __asm__ volatile("dc civac, %0" :: "r"(p) : "memory");
    }
    __asm__ volatile("dsb sy\nisb" ::: "memory");
}

void sl_icache_invalidate_all(void) {
    __asm__ volatile("dsb ish\nic ialluis\ndsb ish\nisb" ::: "memory");
}

uint64_t sl_smc(sl_state_t *st, uint32_t cmd) {
    sl_smc_buf_t *buf = st->smc_buf;
    buf->version      = 1U;
    buf->param_size   = 0x10U;
    buf->cmd          = cmd;
    buf->reserved     = 0U;
    buf->tcb_phys     = (uint64_t)(uintptr_t)st->tcb_buf;
    buf->tcb_size     = st->ready ? SL_TCB_MAX_BYTES : 0ULL;
    buf->tz_data_phys = (uint64_t)(uintptr_t)st->tz_data;
    buf->tz_data_size = st->tz_data_size;

    sl_dcache_clean_invalidate(buf, 0x1000U);
    return sl_smc_call(SL_SMC_FAST_CALL, (uint64_t)(uintptr_t)buf, (uint64_t)cmd, 0ULL);
}

EFI_STATUS sl_create_data(
    EFI_BOOT_SERVICES *bs,
    const void *raw_pe,
    UINTN raw_size,
    sl_state_t *out
) {
    if (!bs || !raw_pe || !out || raw_size < 0x200 || raw_size > SL_TCB_MAX_BYTES) {
        return EFI_INVALID_PARAMETER;
    }

    UINTN tb_len = (UINTN)(sl_tb_end - sl_tb_start);
    UINTN entry_off = (UINTN)((const uint8_t *)(uintptr_t)&sl_el2_entry - sl_tb_start);
    if (tb_len != SL_TB_SIZE || entry_off >= SL_TB_SIZE) {
        return EFI_LOAD_ERROR;
    }

    const uint8_t *pe = (const uint8_t *)raw_pe;
    sl_image_t image;
    if (!sl_validate_image(pe, raw_size, &image)) {
        return EFI_LOAD_ERROR;
    }
    const uint8_t *cert = pe + image.cert_offset;
    uint32_t cert_size = image.cert_size;

    // Allocate 2 MiB loader buffer and unpack PE headers + sections by VirtualAddress.
    UINTN tcb_pages = SL_TCB_MAX_BYTES / 0x1000U;
    EFI_PHYSICAL_ADDRESS tcb_phys = 0;
    EFI_STATUS status = bs->AllocatePages(AllocateAnyPages, EfiLoaderData, tcb_pages, &tcb_phys);
    if (EFI_ERROR(status)) {
        return status;
    }
    uint8_t *tcb_img = (uint8_t *)(uintptr_t)tcb_phys;
    bs->SetMem(tcb_img, SL_TCB_MAX_BYTES, 0);
    bs->CopyMem(tcb_img, pe, image.headers);
    for (uint32_t i = 0; i < image.count; ++i) {
        const uint8_t *sec = image.sections + i * 40U;
        uint32_t raw = sl_rd32(sec + 16);
        if (raw) {
            bs->CopyMem(tcb_img + sl_rd32(sec + 12), pe + sl_rd32(sec + 20), raw);
        }
    }

    // Place the PIC EL2 trampoline + park vectors in EfiRuntimeServicesCode so
    // VBAR_EL2 never points into BootServices or EfiLoaderCode memory.
    EFI_PHYSICAL_ADDRESS trampoline_phys = 0;
    status = bs->AllocatePages(AllocateAnyPages, EfiRuntimeServicesCode, SL_TB_PAGES, &trampoline_phys);
    if (EFI_ERROR(status)) {
        bs->FreePages(tcb_phys, tcb_pages);
        return status;
    }
    bs->CopyMem((void *)(uintptr_t)trampoline_phys, sl_tb_start, SL_TB_SIZE);

    UINTN pages = (cert_size >> 12) + 0x1FU;
    EFI_PHYSICAL_ADDRESS base = 0;
    status = bs->AllocatePages(AllocateAnyPages, EfiLoaderData, pages, &base);
    if (EFI_ERROR(status)) {
        bs->FreePages(trampoline_phys, SL_TB_PAGES);
        bs->FreePages(tcb_phys, tcb_pages);
        return status;
    }
    bs->SetMem((void *)(uintptr_t)base, pages * 0x1000ULL, 0);

    EFI_PHYSICAL_ADDRESS tcg_buf = 0;
    status = bs->AllocatePages(AllocateAnyPages, EfiLoaderData, SL_TCG_BUF_PAGES, &tcg_buf);
    if (EFI_ERROR(status)) {
        bs->FreePages(base, pages);
        bs->FreePages(trampoline_phys, SL_TB_PAGES);
        bs->FreePages(tcb_phys, tcb_pages);
        return status;
    }
    bs->SetMem((void *)(uintptr_t)tcg_buf, SL_TCG_BUF_BYTES, 0xFF);

    sl_smc_buf_t *smc_buf = (sl_smc_buf_t *)(uintptr_t)(base + 0x1000ULL);
    sl_tz_data_t *tz_data = (sl_tz_data_t *)(uintptr_t)(base + 0x2000ULL);
    uint8_t *cert_dst     = (uint8_t *)(uintptr_t)(base + 0x2000ULL + SL_CERT_OFFSET);
    bs->CopyMem(cert_dst, cert, cert_size);

    uint64_t tb_base = (uint64_t)trampoline_phys;
    uint64_t entry = tb_base + (uint64_t)entry_off;
    uint64_t this_size = ((uint64_t)cert_size & ~0xFFFULL) + 0x1C000ULL;

    tz_data->version      = 1U;
    tz_data->cert_offt    = SL_CERT_OFFSET;
    tz_data->cert_size    = cert_size;
    tz_data->tcg_offt     = SL_CERT_OFFSET + cert_size;
    tz_data->tcg_size     = SL_TCG_DATA_SIZE;
    tz_data->tcg_reserved = 0U;
    tz_data->num_entries  = 2U;
    tz_data->pad_1c       = 0U;
    tz_data->this_size    = this_size;
    tz_data->this_phys    = (uint64_t)(uintptr_t)tz_data;
    tz_data->page_size    = 0x1000U;
    tz_data->unk_18       = 0x18U;
    tz_data->tcg_buf_phys = (uint64_t)tcg_buf;
    tz_data->tcg_buf_size = SL_TCG_BUF_BYTES;
    tz_data->pad_44       = 0U;
    tz_data->entry_point  = entry;
    tz_data->tb_virt      = tb_base;
    tz_data->tb_phys      = tb_base;
    tz_data->tb_size      = SL_TB_SIZE;
    tz_data->el2_ctx.jmp_buf_phys = (uint64_t)(uintptr_t)&g_sl_jmp_buf;
    tz_data->el2_ctx.fb_addr      = 0ULL;
    tz_data->el2_ctx.fb_stride    = 0ULL;

    if (tz_data->this_size <= tz_data->cert_offt ||
        tz_data->this_size - tz_data->cert_offt < tz_data->cert_size ||
        tz_data->this_size <= tz_data->tcg_offt ||
        tz_data->this_size - tz_data->tcg_offt < tz_data->tcg_size ||
        tz_data->tb_virt != tz_data->tb_phys) {
        bs->FreePages(tcg_buf, SL_TCG_BUF_PAGES);
        bs->FreePages(base, pages);
        bs->FreePages(trampoline_phys, SL_TB_PAGES);
        bs->FreePages(tcb_phys, tcb_pages);
        return EFI_LOAD_ERROR;
    }

    sl_dcache_clean_invalidate(tcb_img, SL_TCB_MAX_BYTES);
    sl_dcache_clean_invalidate((void *)(uintptr_t)base, pages * 0x1000ULL);
    sl_dcache_clean_invalidate((void *)(uintptr_t)tcg_buf, SL_TCG_BUF_BYTES);
    sl_dcache_clean_invalidate((const void *)(uintptr_t)tb_base, SL_TB_SIZE);
    sl_icache_invalidate_all();

    out->ready           = true;
    out->alloc_base      = base;
    out->alloc_pages     = pages;
    out->tcg_buf         = tcg_buf;
    out->trampoline_phys = trampoline_phys;
    out->smc_buf         = smc_buf;
    out->tz_data         = tz_data;
    out->tz_data_size    = this_size;
    out->tcb_buf         = tcb_img;
    out->tcb_size        = SL_TCB_MAX_BYTES;
    return EFI_SUCCESS;
}

void sl_free_data(EFI_BOOT_SERVICES *bs, sl_state_t *st) {
    if (!bs || !st) {
        return;
    }
    if (st->tcg_buf) {
        bs->FreePages(st->tcg_buf, SL_TCG_BUF_PAGES);
    }
    if (st->alloc_base && st->alloc_pages) {
        bs->FreePages(st->alloc_base, st->alloc_pages);
    }
    if (st->trampoline_phys) {
        bs->FreePages(st->trampoline_phys, SL_TB_PAGES);
    }
    if (st->tcb_buf) {
        bs->FreePages((EFI_PHYSICAL_ADDRESS)(uintptr_t)st->tcb_buf, SL_TCB_MAX_BYTES / 0x1000U);
    }
    st->ready = false;
    st->alloc_base = 0;
    st->alloc_pages = 0;
    st->tcg_buf = 0;
    st->trampoline_phys = 0;
    st->smc_buf = NULL;
    st->tz_data = NULL;
    st->tz_data_size = 0;
    st->tcb_buf = NULL;
    st->tcb_size = 0;
}
