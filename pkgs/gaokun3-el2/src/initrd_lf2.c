// SPDX-License-Identifier: GPL-2.0-only
// Temporary LINUX_EFI_INITRD_MEDIA_GUID LoadFile2 provider for standalone
// gaokun3-el2 EFI images (used when the bootloader does not install initrd).

#include "initrd_lf2.h"

typedef struct __attribute__((packed)) {
    EFI_DEVICE_PATH_PROTOCOL header;
    EFI_GUID                 guid;
} gk_vendor_dp_t;

typedef struct __attribute__((packed)) {
    gk_vendor_dp_t           initrd_node;
    EFI_DEVICE_PATH_PROTOCOL end_node;
} gk_initrd_dp_t;

static EFI_BOOT_SERVICES *g_lf2_bs;
static const uint8_t *g_initrd_data;
static uint32_t g_initrd_size;

static gk_initrd_dp_t g_initrd_dp = {
    .initrd_node = {
        .header = {
            .Type = EFI_DP_MEDIA_TYPE,
            .SubType = EFI_DP_VENDOR_SUBTYPE,
            .Length = { (uint8_t)sizeof(gk_vendor_dp_t), 0U },
        },
        .guid = {
            0x5568E427, 0x68FC, 0x4F3D,
            { 0xAC, 0x74, 0xCA, 0x55, 0x52, 0x31, 0xCC, 0x68 }
        },
    },
    .end_node = {
        .Type = EFI_DP_END_TYPE,
        .SubType = EFI_DP_END_ENTIRE,
        .Length = { (uint8_t)sizeof(EFI_DEVICE_PATH_PROTOCOL), 0U },
    },
};

static EFI_STATUS EFIAPI initrd_load_file(
    EFI_LOAD_FILE2_PROTOCOL *This,
    EFI_DEVICE_PATH_PROTOCOL *FilePath,
    bool BootPolicy,
    UINTN *BufferSize,
    void *Buffer
) {
    (void)This;
    (void)FilePath;
    if (BootPolicy) {
        return EFI_UNSUPPORTED;
    }
    if (!BufferSize || !g_initrd_data || g_initrd_size == 0U) {
        return EFI_INVALID_PARAMETER;
    }
    if (!Buffer || *BufferSize < g_initrd_size) {
        *BufferSize = g_initrd_size;
        return EFI_BUFFER_TOO_SMALL;
    }
    g_lf2_bs->CopyMem(Buffer, g_initrd_data, g_initrd_size);
    *BufferSize = g_initrd_size;
    return EFI_SUCCESS;
}

static EFI_LOAD_FILE2_PROTOCOL g_lf2_proto = {
    .LoadFile = initrd_load_file,
};

EFI_STATUS gk_initrd_lf2_install(
    EFI_BOOT_SERVICES *bs,
    const uint8_t *data,
    uint32_t size,
    gk_initrd_lf2_t *out
) {
    if (!bs || !out) return EFI_INVALID_PARAMETER;
    out->handle = NULL;
    out->installed = false;
    if (!data || size == 0U) {
        return EFI_SUCCESS;
    }

    // Respect any initrd already installed by the bootloader (e.g. systemd-boot).
    void *dp = &g_initrd_dp;
    EFI_HANDLE existing = NULL;
    if (bs->LocateDevicePath &&
        !EFI_ERROR(bs->LocateDevicePath(&gEfiLoadFile2ProtocolGuid, &dp, &existing)) &&
        existing != NULL) {
        return EFI_SUCCESS;
    }

    g_lf2_bs = bs;
    g_initrd_data = data;
    g_initrd_size = size;

    EFI_HANDLE h = NULL;
    EFI_STATUS status = bs->InstallMultipleProtocolInterfaces(
        &h,
        &gEfiDevicePathProtocolGuid, &g_initrd_dp,
        &gEfiLoadFile2ProtocolGuid, &g_lf2_proto,
        NULL
    );
    if (EFI_ERROR(status)) {
        return status;
    }
    out->handle = h;
    out->installed = true;
    return EFI_SUCCESS;
}

void gk_initrd_lf2_uninstall(EFI_BOOT_SERVICES *bs, gk_initrd_lf2_t *state) {
    if (!bs || !state || !state->installed || !state->handle) {
        return;
    }
    (void)bs->UninstallMultipleProtocolInterfaces(
        state->handle,
        &gEfiDevicePathProtocolGuid, &g_initrd_dp,
        &gEfiLoadFile2ProtocolGuid, &g_lf2_proto,
        NULL
    );
    state->handle = NULL;
    state->installed = false;
    g_initrd_data = NULL;
    g_initrd_size = 0U;
}
