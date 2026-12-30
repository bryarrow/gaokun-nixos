// SPDX-License-Identifier: GPL-2.0-only
// Bounded lookup of named PE32+ sections inside a loaded EFI image.
// Section names must be <= 8 ASCII bytes (standard PE short names, no COFF
// string table required at UEFI runtime).

#ifndef GAOKUN3_PE_SECTIONS_H
#define GAOKUN3_PE_SECTIONS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    const uint8_t *data;
    uint32_t size;
} gk_pe_section_t;

static inline uint16_t gk_pe_rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static inline uint32_t gk_pe_rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline bool gk_pe_name_eq(const uint8_t raw[8], const char *name) {
    if (!name || !*name) return false;
    size_t i = 0;
    for (; i < 8 && name[i] != '\0'; ++i) {
        if (raw[i] != (uint8_t)name[i]) return false;
    }
    if (i == 8 && name[i] != '\0') return false;
    for (; i < 8; ++i) {
        if (raw[i] != 0) return false;
    }
    return true;
}

// Find a loaded PE32+ section by short name (<= 8 bytes) in memory-mapped image
// [image_base, image_base + image_size). Returns true only if the entire
// section payload fits within image_size.
static inline bool gk_pe_find_section(
    const void *image_base,
    uint64_t image_size,
    const char *name,
    gk_pe_section_t *out
) {
    if (!image_base || !name || !out || image_size < 0x200) {
        return false;
    }
    const uint8_t *base = (const uint8_t *)image_base;
    if (gk_pe_rd16(base) != 0x5A4DU) {
        return false;
    }
    uint32_t pe_off = gk_pe_rd32(base + 0x3c);
    if (pe_off < 0x40U || (uint64_t)pe_off + 24U > image_size) {
        return false;
    }
    const uint8_t *nt = base + pe_off;
    if (gk_pe_rd32(nt) != 0x4550U || gk_pe_rd16(nt + 4) != 0xAA64U) {
        return false;
    }
    uint32_t count = gk_pe_rd16(nt + 6);
    uint32_t opt_size = gk_pe_rd16(nt + 20);
    if (!count || count > 96U || opt_size < 112U ||
        (uint64_t)pe_off + 24U + (uint64_t)opt_size > image_size) {
        return false;
    }
    const uint8_t *oh = nt + 24U;
    if (gk_pe_rd16(oh) != 0x20BU) {
        return false;
    }
    uint64_t sec_table = (uint64_t)pe_off + 24ULL + (uint64_t)opt_size;
    if (sec_table + (uint64_t)count * 40ULL > image_size) {
        return false;
    }

    for (uint32_t i = 0; i < count; ++i) {
        const uint8_t *sec = base + sec_table + (uint64_t)i * 40ULL;
        if (!gk_pe_name_eq(sec, name)) {
            continue;
        }
        uint32_t vsize = gk_pe_rd32(sec + 8);
        uint32_t vaddr = gk_pe_rd32(sec + 12);
        uint32_t rsize = gk_pe_rd32(sec + 16);
        uint32_t payload = vsize ? vsize : rsize;
        if (!payload || (uint64_t)vaddr >= image_size ||
            (uint64_t)payload > image_size - (uint64_t)vaddr) {
            return false;
        }
        out->data = base + vaddr;
        out->size = payload;
        return true;
    }
    return false;
}

#endif // GAOKUN3_PE_SECTIONS_H
