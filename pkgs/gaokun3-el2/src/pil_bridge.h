// SPDX-License-Identifier: GPL-2.0-only
// Boundary between main.c (efi_min.h) and qebspil/libfdt (gnu-efi headers).

#ifndef GAOKUN3_PIL_BRIDGE_H
#define GAOKUN3_PIL_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct {
    const uint8_t *adsp_data;
    uint32_t       adsp_size;
    const uint8_t *cdsp_data;
    uint32_t       cdsp_size;
    const uint8_t *slpi_data;
    uint32_t       slpi_size;
} gk_embedded_fws_t;

// Verify that the provided FDT is valid and configured for EL2 (either
// gpu_zap_shader is disabled or at least one enabled remoteproc carries
// qcom,broken-reset).
bool gk_fdt_is_el2(const void *dtb);

// Prepare all enabled remoteprocs marked with qcom,broken-reset in @dtb and
// register the late ExitBootServices callback to start them. Firmware is
// searched on ESP volumes (\firmware\<firmware-name>) first, falling back to
// embedded PE sections in @embedded.
// Returns 0 on success (including if no remoteprocs require preloading),
// non-zero EFI_STATUS on fatal error.
uint64_t gk_pil_prepare_from_dtb(
    void *image_handle,
    void *system_table,
    const void *dtb,
    const gk_embedded_fws_t *embedded,
    uint32_t *out_prepared_count
);

// Release all PIL resources and close the late EBS event if StartImage returns
// before ExitBootServices.
void gk_pil_cleanup(void);

#endif // GAOKUN3_PIL_BRIDGE_H
