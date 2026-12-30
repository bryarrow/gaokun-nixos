// SPDX-License-Identifier: BSD-3-Clause
// Bound all PE32+ file offsets and RVAs before allocating or copying tcblaunch.exe.
// Structural validation only; QHEE firmware authenticates the Microsoft signature.
// Derived from gaokun3/macos efi/slbounce/sl_image.h (BSD-3-Clause).

#ifndef GAOKUN3_SL_IMAGE_H
#define GAOKUN3_SL_IMAGE_H

#include "sl.h"

typedef struct {
    const uint8_t *sections;
    uint32_t count, headers, cert_offset, cert_size;
} sl_image_t;

static inline uint16_t sl_rd16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static inline uint32_t sl_rd32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) |
           ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static inline uint32_t sl_mapped_size(const uint8_t *sec) {
    uint32_t virt = sl_rd32(sec + 8), raw = sl_rd32(sec + 16);
    return virt > raw ? virt : raw;
}

static inline bool sl_ranges_overlap(uint32_t a, uint32_t n, uint32_t b, uint32_t m) {
    return n && m && (uint64_t)a + n > b && (uint64_t)b + m > a;
}

// The security directory is a file range. Every WIN_CERTIFICATE record is
// padded to an 8-byte boundary and must fit, including in multi-signed images.
static inline bool sl_valid_certificates(const uint8_t *cert, uint32_t bytes) {
    if (!bytes || (bytes & 7U)) return false;
    while (bytes) {
        if (bytes < 8U) return false;
        uint32_t len = sl_rd32(cert);
        if (len <= 8U || len > bytes || sl_rd16(cert + 4) != 0x0200U ||
            sl_rd16(cert + 6) != 0x0002U) return false;
        uint32_t stride = (len + 7U) & ~7U;
        cert += stride;
        bytes -= stride;
    }
    return true;
}

static inline bool sl_validate_image(const uint8_t *pe, uint64_t size, sl_image_t *out) {
    if (!pe || !out || size < 0x200 || size > SL_TCB_MAX_BYTES ||
        sl_rd16(pe) != 0x5A4D) return false;
    uint32_t off = sl_rd32(pe + 0x3c);
    if (off < 0x40 || off > size - 24U) return false;
    const uint8_t *nt = pe + off;
    uint32_t count = sl_rd16(nt + 6), opt = sl_rd16(nt + 20);
    if (sl_rd32(nt) != 0x4550 || sl_rd16(nt + 4) != 0xaa64 || !count || count > 96 ||
        opt < 112 + 5 * 8 || opt > size - off - 24U) return false;
    const uint8_t *oh = nt + 24;
    uint32_t dirs = sl_rd32(oh + 108);
    if (sl_rd16(oh) != 0x20b || sl_rd16(oh + 68) != 16 ||
        dirs < 5 || dirs > (opt - 112) / 8) return false;
    uint32_t image = sl_rd32(oh + 56), headers = sl_rd32(oh + 60);
    uint32_t table = off + 24 + opt;
    if (headers > size || headers > image || image > SL_TCB_MAX_BYTES ||
        table > headers || count * 40 > headers - table) return false;

    uint32_t cert = sl_rd32(oh + 144), len = sl_rd32(oh + 148);
    if ((cert & 7U) || cert < headers || cert > size || len > size - cert ||
        !sl_valid_certificates(pe + cert, len)) return false;

    const uint8_t *first = pe + table;
    for (uint32_t i = 0; i < count; i++) {
        const uint8_t *sec = first + 40 * i;
        uint32_t va = sl_rd32(sec + 12), mapped = sl_mapped_size(sec);
        uint32_t bytes = sl_rd32(sec + 16), raw = sl_rd32(sec + 20);
        if (va > image || mapped > image - va || (mapped && va < headers)) return false;
        if (bytes && (raw < headers || raw > size || bytes > size - raw ||
                      sl_ranges_overlap(raw, bytes, cert, len))) return false;
        for (uint32_t j = 0; j < i; j++) {
            const uint8_t *prev = first + 40 * j;
            if (sl_ranges_overlap(va, mapped, sl_rd32(prev + 12), sl_mapped_size(prev)) ||
                sl_ranges_overlap(raw, bytes, sl_rd32(prev + 20), sl_rd32(prev + 16))) return false;
        }
    }
    *out = (sl_image_t){first, count, headers, cert, len};
    return true;
}

#endif // GAOKUN3_SL_IMAGE_H
