// SPDX-License-Identifier: GPL-2.0-only
// SC8280XP PIL carveout bounds & UEFI MemoryMap reservation validator.
// Derived from gaokun3/macos efi/adsp/GaokunAdspMap.h (GPL-2.0-only).

#ifndef GAOKUN3_PIL_MAP_H
#define GAOKUN3_PIL_MAP_H

#include <stddef.h>
#include <stdint.h>

#define GK_ADSP_BASE    0x86c00000u
#define GK_ADSP_SIZE    0x02000000u
#define GK_SLPI_BASE    0x88c00000u
#define GK_SLPI_SIZE    0x01500000u
#define GK_NSP0_BASE    0x8a100000u
#define GK_NSP0_SIZE    0x01e00000u
#define GK_GPU_ZAP_BASE 0x8bf00000u

#define GK_EFI_RESERVED_MEMORY_TYPE 0U
#define GK_EFI_MEMORY_RUNTIME       0x8000000000000000ULL

typedef struct {
    uint32_t type;
    uint32_t pad;
    uint64_t physical_start;
    uint64_t virtual_start;
    uint64_t number_of_pages;
    uint64_t attribute;
} gk_efi_mem_desc_t;

_Static_assert(sizeof(gk_efi_mem_desc_t) == 40U, "UEFI memory descriptor size mismatch");
_Static_assert((uint64_t)GK_ADSP_BASE + (uint64_t)GK_ADSP_SIZE == (uint64_t)GK_SLPI_BASE,
               "ADSP and SLPI carveouts must be contiguous and disjoint");
_Static_assert((uint64_t)GK_SLPI_BASE + (uint64_t)GK_SLPI_SIZE == (uint64_t)GK_NSP0_BASE,
               "SLPI and NSP0 carveouts must be contiguous and disjoint");
_Static_assert((uint64_t)GK_NSP0_BASE + (uint64_t)GK_NSP0_SIZE == (uint64_t)GK_GPU_ZAP_BASE,
               "NSP0 carveout must abut pil_gpu_mem without overlap");

// Verify that [base, base + size) is completely covered by non-overlapping,
// non-runtime EfiReservedMemoryType entries in the UEFI memory map.
static inline int gk_region_reserved(const void *map, size_t bytes, size_t stride,
                                     uint64_t base, uint64_t size) {
    if (!map || ((uintptr_t)map & 7U) || stride < sizeof(gk_efi_mem_desc_t) || stride > 1024U ||
        (stride & 7U) || bytes % stride || !bytes || bytes / stride > 4096U ||
        !size || (base & 4095U) || (size & 4095U) || base > (~(uint64_t)0 - size)) {
        return 0;
    }
    const uint64_t last = base + size;
    uint64_t coverage = 0;
    for (size_t i = 0; i < bytes; i += stride) {
        const gk_efi_mem_desc_t *d = (const gk_efi_mem_desc_t *)((const uint8_t *)map + i);
        if (!d->number_of_pages || (d->physical_start & 4095U) ||
            d->number_of_pages > ((~(uint64_t)0 - d->physical_start) >> 12)) {
            return 0;
        }
        const uint64_t end = d->physical_start + (d->number_of_pages << 12);
        if (end <= base || d->physical_start >= last) continue;
        if (d->type != GK_EFI_RESERVED_MEMORY_TYPE || (d->attribute & GK_EFI_MEMORY_RUNTIME)) {
            return 0;
        }
        const uint64_t lo = d->physical_start < base ? base : d->physical_start;
        const uint64_t hi = end > last ? last : end;
        for (size_t j = 0; j < i; j += stride) {
            const gk_efi_mem_desc_t *p = (const gk_efi_mem_desc_t *)((const uint8_t *)map + j);
            if (p->physical_start < hi && p->physical_start + (p->number_of_pages << 12) > lo) {
                return 0;
            }
        }
        coverage += hi - lo;
    }
    return coverage == size;
}

static inline int gk_pil_region_known(uint32_t base, uint32_t size) {
    if (base == GK_ADSP_BASE && size == GK_ADSP_SIZE) return 1;
    if (base == GK_SLPI_BASE && size == GK_SLPI_SIZE) return 1;
    if (base == GK_NSP0_BASE && size == GK_NSP0_SIZE) return 1;
    return 0;
}

#endif // GAOKUN3_PIL_MAP_H
