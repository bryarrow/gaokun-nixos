// SPDX-License-Identifier: GPL-2.0-only
// Offline host unit tests for gaokun3-el2 PE32+, memory-map, carveout and
// embedded PE-section parsing invariants. No proprietary binaries required.

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "pe_sections.h"
#include "pil_map.h"
#include "sl_image.h"
#include "sl_map.h"

static void put16(uint8_t *p, uint16_t value) {
    p[0] = (uint8_t)(value & 0xFFU);
    p[1] = (uint8_t)((value >> 8) & 0xFFU);
}

static void put32(uint8_t *p, uint32_t value) {
    for (unsigned i = 0; i != 4; ++i) {
        p[i] = (uint8_t)(value >> (8U * i));
    }
}

static void sl_image_tests(void) {
    enum { nt = 0x80, opt = nt + 24, table = opt + 240, cert = 0x600, size = cert + 24 };
    uint8_t data[size] = {0};
    put32(data, 0x5A4DU);
    put32(data + 0x3C, nt);
    put32(data + nt, 0x4550U);
    put32(data + nt + 4, 0x2AA64U);
    put32(data + nt + 20, 240U);
    put32(data + opt, 0x20BU);
    put32(data + opt + 56, 0x3000U);
    put32(data + opt + 60, 0x200U);
    put32(data + opt + 68, 16U);
    put32(data + opt + 108, 16U);
    put32(data + opt + 144, cert);
    put32(data + opt + 148, size - cert);
    put32(data + cert, 21U);
    put32(data + cert + 4, 0x20200U);

    for (unsigned i = 0; i < 2; ++i) {
        uint8_t *sec = data + table + 40U * i;
        put32(sec + 8, 0x180U);
        put32(sec + 12, 0x1000U * (i + 1U));
        put32(sec + 16, 0x200U);
        put32(sec + 20, 0x200U * (i + 1U));
    }

    sl_image_t image;
    assert(sl_validate_image(data, size, &image));
    assert(image.sections == data + table && image.count == 2 && image.headers == 0x200U);
    assert(image.cert_size == 24U && image.cert_offset == cert);
    assert(!sl_validate_image(data, SL_TCB_MAX_BYTES + 1ULL, &image));

    for (unsigned n = 1; n < size; ++n) {
        uint8_t *short_file = malloc(n);
        assert(short_file);
        memcpy(short_file, data, n);
        assert(!sl_validate_image(short_file, n, &image));
        free(short_file);
    }

    const uint32_t bad[][2] = {
        {0, 0}, {0x3C, UINT32_MAX}, {nt + 4, 0x28664U}, {nt + 4, 0xAA64U},
        {nt + 4, 0x61AA64U}, {nt + 20, 80U}, {opt, 0x10BU}, {opt + 68, 10U},
        {opt + 56, 0x200001U}, {opt + 56, 0x2180U}, {opt + 60, table + 79U},
        {opt + 108, 4U}, {opt + 108, 17U}, {opt + 144, 0x100U}, {opt + 144, cert - 8U},
        {opt + 144, 0xFFFFFFFCU}, {opt + 148, 20U}, {opt + 148, 32U},
        {cert, 8U}, {cert, 25U}, {cert, 16U}, {cert + 4, 0x10200U},
        {table + 8, UINT32_MAX}, {table + 12, 0U}, {table + 16, UINT32_MAX},
        {table + 20, 4U}, {table + 20, UINT32_MAX}, {table + 40 + 12, 0x11FFU},
        {table + 40 + 20, 0x3FFU}, {table + 40 + 12, 0x2E01U},
    };
    for (unsigned i = 0; i < sizeof(bad) / sizeof(*bad); ++i) {
        uint8_t *field = data + bad[i][0];
        uint32_t old = sl_rd32(field);
        put32(field, bad[i][1]);
        assert(!sl_validate_image(data, size, &image));
        put32(field, old);
    }

    // Zero-filled BSS section is valid unless it overlaps an earlier VA range.
    put32(data + table + 40 + 16, 0U);
    assert(sl_validate_image(data, size, &image));
    put32(data + table + 40 + 12, 0x1100U);
    assert(!sl_validate_image(data, size, &image));
}

static void copy_mem(void *dst, const void *src, UINTN n) {
    memcpy(dst, src, (size_t)n);
}

static void sl_map_tests(void) {
    EFI_BOOT_SERVICES bs = { .CopyMem = copy_mem };
    EFI_MEMORY_DESCRIPTOR desc = { .PhysicalStart = 0x1000, .NumberOfPages = 2 };
    EFI_MEMORY_DESCRIPTOR saved = {0};
    sl_map_t map = { .data = (uint8_t *)&saved, .capacity = sizeof(saved) };

    assert(sl_snapshot(&map, &bs, &desc, sizeof(desc), sizeof(desc), 123));
    desc.NumberOfPages = 0;
    assert(saved.NumberOfPages == 2 && map.key == 123);

    uint64_t end = 0;
    assert(sl_region_end(&saved, &end) && end == 0x3000);
    assert(sl_live_stack(0x1FF0, 0x2038, end) == 96);
    assert(sl_live_stack(0x1FC0, 0x1FF0, 0x2000) == 64);
    assert(!sl_live_stack(0x1FF0, 0x2038, 0x2000));
    assert(!sl_live_stack(0x1FF0, 0x1FE0, end));
    assert(!sl_live_stack(0x1FF0, 0x1FF2, end));
    assert(!sl_live_stack(0x1000, 0x5000, 0x8000));

    assert(!sl_region_end(&desc, &end));
    desc.NumberOfPages = UINT64_MAX;
    assert(!sl_region_end(&desc, &end));
    assert(!sl_snapshot(&map, &bs, &desc, sizeof(desc) + 1, sizeof(desc), 124));
    assert(!map.bytes);
    assert(!sl_snapshot(&map, &bs, &desc, sizeof(desc), 0, 125));
    assert(!sl_snapshot(&map, &bs, &desc, sizeof(desc) - 1, sizeof(desc), 126));
}

static void pil_map_tests(void) {
    assert(gk_pil_region_known(GK_ADSP_BASE, GK_ADSP_SIZE));
    assert(gk_pil_region_known(GK_SLPI_BASE, GK_SLPI_SIZE));
    assert(gk_pil_region_known(GK_NSP0_BASE, GK_NSP0_SIZE));
    assert(!gk_pil_region_known(GK_ADSP_BASE, GK_ADSP_SIZE + 0x1000U));
    assert(!gk_pil_region_known(GK_GPU_ZAP_BASE, 0x2000U));

    // Exact split coverage (unsorted) across ADSP carveout succeeds.
    gk_efi_mem_desc_t good[3] = {
        { .type = GK_EFI_RESERVED_MEMORY_TYPE, .physical_start = GK_ADSP_BASE + 0x1000000U,
          .number_of_pages = 0x1000000U >> 12, .attribute = 0 },
        { .type = EfiConventionalMemory, .physical_start = 0x90000000U,
          .number_of_pages = 16, .attribute = 0 },
        { .type = GK_EFI_RESERVED_MEMORY_TYPE, .physical_start = GK_ADSP_BASE,
          .number_of_pages = 0x1000000U >> 12, .attribute = 0 },
    };
    assert(gk_region_reserved(good, sizeof(good), sizeof(good[0]), GK_ADSP_BASE, GK_ADSP_SIZE));

    // Missing one page fails.
    good[2].number_of_pages -= 1;
    assert(!gk_region_reserved(good, sizeof(good), sizeof(good[0]), GK_ADSP_BASE, GK_ADSP_SIZE));
    good[2].number_of_pages += 1;

    // Runtime attribute on reserved region is rejected.
    good[0].attribute = GK_EFI_MEMORY_RUNTIME;
    assert(!gk_region_reserved(good, sizeof(good), sizeof(good[0]), GK_ADSP_BASE, GK_ADSP_SIZE));
    good[0].attribute = 0;

    // Overlapping reserved descriptors are rejected.
    gk_efi_mem_desc_t overlap[2] = {
        { .type = GK_EFI_RESERVED_MEMORY_TYPE, .physical_start = GK_SLPI_BASE,
          .number_of_pages = 0x1000000U >> 12, .attribute = 0 },
        { .type = GK_EFI_RESERVED_MEMORY_TYPE, .physical_start = GK_SLPI_BASE + 0x800000U,
          .number_of_pages = (GK_SLPI_SIZE - 0x800000U) >> 12, .attribute = 0 },
    };
    assert(!gk_region_reserved(overlap, sizeof(overlap), sizeof(overlap[0]),
                               GK_SLPI_BASE, GK_SLPI_SIZE));

    // Non-reserved type overlapping target fails.
    good[2].type = EfiLoaderData;
    assert(!gk_region_reserved(good, sizeof(good), sizeof(good[0]), GK_ADSP_BASE, GK_ADSP_SIZE));
}

static void pe_sections_tests(void) {
    enum { nt = 0x80, opt = nt + 24, table = opt + 240, img_size = 0x4000 };
    uint8_t img[img_size] = {0};
    put16(img, 0x5A4DU);
    put32(img + 0x3C, nt);
    put32(img + nt, 0x4550U);
    put16(img + nt + 4, 0xAA64U);
    put16(img + nt + 6, 3U);
    put16(img + nt + 20, 240U);
    put16(img + opt, 0x20BU);

    // Section 0: ".linux" (6 bytes)
    uint8_t *s0 = img + table;
    memcpy(s0, ".linux", 6);
    put32(s0 + 8, 12U);
    put32(s0 + 12, 0x1000U);
    memcpy(img + 0x1000, "LINUXPAYLOAD", 12);

    // Section 1: ".cmdline" (exact 8 bytes, no NUL in PE header name field)
    uint8_t *s1 = img + table + 40;
    memcpy(s1, ".cmdline", 8);
    put32(s1 + 8, 9U);
    put32(s1 + 12, 0x2000U);
    memcpy(img + 0x2000, "init=/bin", 9);

    // Section 2: ".tcb" with out-of-bounds vsize (must be rejected)
    uint8_t *s2 = img + table + 80;
    memcpy(s2, ".tcb", 4);
    put32(s2 + 8, 0x2000U);
    put32(s2 + 12, 0x3000U);

    gk_pe_section_t out = {0};
    assert(gk_pe_find_section(img, img_size, ".linux", &out));
    assert(out.size == 12U && memcmp(out.data, "LINUXPAYLOAD", 12) == 0);

    assert(gk_pe_find_section(img, img_size, ".cmdline", &out));
    assert(out.size == 9U && memcmp(out.data, "init=/bin", 9) == 0);

    assert(!gk_pe_find_section(img, img_size, ".cmdlineX", &out));
    assert(!gk_pe_find_section(img, img_size, ".dtb", &out));
    assert(!gk_pe_find_section(img, img_size, ".tcb", &out));

    // Fix .tcb bounds and verify lookup succeeds.
    put32(s2 + 8, 0x200U);
    assert(gk_pe_find_section(img, img_size, ".tcb", &out));
    assert(out.size == 0x200U && out.data == img + 0x3000U);

    // Corrupt machine type -> rejected.
    put16(img + nt + 4, 0x8664U);
    assert(!gk_pe_find_section(img, img_size, ".linux", &out));
}

int main(void) {
    sl_image_tests();
    sl_map_tests();
    pil_map_tests();
    pe_sections_tests();
    puts("PASS gaokun3-el2 host unit tests (sl_image, sl_map, pil_map, pe_sections)");
    return 0;
}
