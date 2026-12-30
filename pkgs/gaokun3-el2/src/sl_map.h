// SPDX-License-Identifier: BSD-3-Clause
// Firmware memory-map snapshot & live-stack bounds helpers.
// Derived from gaokun3/macos efi/slbounce/sl_map.h (BSD-3-Clause).

#ifndef GAOKUN3_SL_MAP_H
#define GAOKUN3_SL_MAP_H

#include "efi_min.h"

typedef struct {
    uint8_t *data;
    UINTN capacity, bytes, stride, key;
} sl_map_t;

static inline bool sl_snapshot(sl_map_t *m, EFI_BOOT_SERVICES *bs, const void *data,
                               UINTN bytes, UINTN stride, UINTN key) {
    m->bytes = 0;
    if (!data || !m->data || !bytes || bytes > m->capacity ||
        stride < sizeof(EFI_MEMORY_DESCRIPTOR) || (stride & 7) ||
        bytes % stride) return false;
    bs->CopyMem(m->data, data, bytes);
    m->stride = stride;
    m->key = key;
    m->bytes = bytes;
    return true;
}

static inline bool sl_region_end(const EFI_MEMORY_DESCRIPTOR *d, uint64_t *end) {
    const uint64_t start = d->PhysicalStart;
    if ((start & 0xfff) || !d->NumberOfPages ||
        d->NumberOfPages > ((UINT64_MAX - start) >> 12)) return false;
    *end = start + (d->NumberOfPages << 12);
    return true;
}

// AArch64 frame record = saved FP and LR. Cover the live hook frame even
// when it straddles a page, without speculating past the containing region.
static inline UINTN sl_live_stack(uint64_t sp, uint64_t fp, uint64_t end) {
    if (!sp || (sp & 15) || (fp & 7) || sp > fp || fp >= end || end - fp < 16 ||
        (end & 0xfff) || fp - sp > 0x4000 - 16) return 0;
    return ((fp - sp + 31) & ~15ULL);
}

#endif // GAOKUN3_SL_MAP_H
