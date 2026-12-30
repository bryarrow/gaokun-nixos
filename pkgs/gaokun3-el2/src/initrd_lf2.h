// SPDX-License-Identifier: GPL-2.0-only
// Optional temporary EFI_LOAD_FILE2_PROTOCOL provider for embedded .initrd.

#ifndef GAOKUN3_INITRD_LF2_H
#define GAOKUN3_INITRD_LF2_H

#include "efi_min.h"

typedef struct {
    EFI_HANDLE handle;
    bool       installed;
} gk_initrd_lf2_t;

// Install a temporary LINUX_EFI_INITRD_MEDIA_GUID LoadFile2 provider serving
// [data, data + size) unless an external bootloader already installed one.
EFI_STATUS gk_initrd_lf2_install(
    EFI_BOOT_SERVICES *bs,
    const uint8_t *data,
    uint32_t size,
    gk_initrd_lf2_t *out
);

void gk_initrd_lf2_uninstall(EFI_BOOT_SERVICES *bs, gk_initrd_lf2_t *state);

#endif // GAOKUN3_INITRD_LF2_H
