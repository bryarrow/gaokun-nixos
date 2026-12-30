# Huawei MateBook E Go 2023 EL2 / KVM Guide

> **Status**: Verified on hardware — the standalone `gaokun3-el2` EFI application and `nixosModules.gaokun3-el2` profile via `systemd-boot` (wrapped `Image` mode) have been verified on a physical Huawei MateBook E Go 2023 (KVM VHE virtualization, SMMUv3/v2, ADSP/CDSP/SLPI preload, physical speakers and built-in mic, GPU/display, Iris hardware video encode/decode, fingerprint reader, camera enumeration, WCN6855 Wi-Fi/Bluetooth, EC/USB-C/input, and `s2idle` suspend/resume all work). The single-file `gaokun3El2Efi` chainload path for GRUB/Limine has not yet been separately verified; keeping a fallback EL1 boot entry via `specialisation` is still recommended.

## 1. Overview

By default, NixOS on the Huawei MateBook E Go 2023 (`gaokun3` / SC8280XP) boots at Exception Level 1 (EL1) under Qualcomm's hypervisor (QHEE). Importing `gaokun3.nixosModules.gaokun3-el2` enables booting at Exception Level 2 (EL2) so Linux can initialize KVM hardware virtualization while retaining ADSP, CDSP (NSP0), and SLPI remoteproc functionality.

Key design points in this repository:

- **Single shared kernel**: EL1 and EL2 share the same `linux-gaokun3` kernel package; there is no separate `linux-gaokun3-el2` kernel build.
- **Standalone EFI application**: `gaokun3-el2` combines Qualcomm Secure Launch (EL1→EL2) and remoteproc DSP preloading into a single per-boot ARM64 EFI application. It does not install global UEFI drivers into `\EFI\systemd\drivers\` and does not use `boot.loader.systemd-boot.extraFiles`.
- **Zero manual ESP files by default**: The EL2 hardware profile embeds `tcblaunch.exe` (fetched directly from the Microsoft Public Symbol Server via `tcblaunch-gaokun3`) and the three DSP firmware images (`qcadsp8280.mbn`, `qccdsp8280.mbn`, `qcslpi8280.mbn` from `linux-firmware-gaokun3`) inside the wrapped EFI application, while still allowing runtime overrides from the ESP.

## 2. Recommended NixOS Configuration

Keep EL1 as your default boot entry and expose EL2 as a NixOS `specialisation` so you always have a clean recovery entry in the boot manager menu:

```nix
{ lib, ... }:
{
  imports = [
    gaokun3.nixosModules.gaokun3
  ];

  # Both linux-firmware-gaokun3 (UUP firmware) and tcblaunch-gaokun3
  # (Microsoft-signed Secure Launch binary) are unfree and must be explicitly
  # allowed by the user.
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "linux-firmware-gaokun3"
      "tcblaunch-gaokun3"
    ];

  specialisation.el2.configuration = {
    system.nixos.tags = [ "el2" ];
    imports = [
      gaokun3.nixosModules.gaokun3-el2
    ];
  };
}
```

If you want EL2 as the primary profile directly, import `gaokun3.nixosModules.gaokun3-el2` instead of `gaokun3.nixosModules.gaokun3` (it already includes the base hardware profile).

## 3. Boot Manager Usage

The EL2 hardware profile does not configure `boot.loader.*`; boot manager selection remains part of your system configuration.

### `systemd-boot` (Recommended)

No additional boot manager configuration is required. `modules/gaokun3-el2.nix` wraps the `linux-gaokun3` `Image` inside the `gaokun3-el2` standalone EFI application and sets `hardware.deviceTree.name` to `qcom/sc8280xp-huawei-gaokun3-el2.dtb`. `systemd-boot` launches it directly via UEFI `LoadImage`/`StartImage`, preserving generation rollback and kernel command-line editing.

### GRUB, Limine, rEFInd, or Direct UEFI Boot

On ARM64, GRUB's `linux` command and Limine's `protocol: linux` parse the raw Linux Image header rather than invoking the UEFI PE entry point, which bypasses the EL2 stub. For these boot managers, use the self-contained single-file EFI application produced at `config.system.build.gaokun3El2Efi` (which bundles `.linux`, `.initrd`, `.dtb`, `.cmdline`, `.tcb`, and DSP firmware) and launch it via `chainloader` (GRUB) or `protocol: efi_chainload` (Limine).

## 4. Runtime ESP Overrides & Offline Fallback

Even though `tcblaunch.exe` and the DSP firmware are embedded by default, `gaokun3-el2` checks the ESP first at boot time so you can test alternate files without rebuilding:

- **`tcblaunch.exe` override search order** (checked across FAT volumes):
  1. `tcblaunch.exe` in the same directory as the launched EFI image
  2. `\EFI\gaokun3\tcblaunch.exe`
  3. `\tcblaunch.exe`
  4. Embedded `.tcb` section (fallback)
- **DSP firmware override path**:
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qcadsp8280.mbn`
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qccdsp8280.mbn`
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qcslpi8280.mbn`
  - If an override file is absent, the embedded `.qadsp` / `.qcdsp` / `.qslpi` section is used.

If `tcblaunch.exe` validation fails, QHEE rejects Secure Launch, or an EL1 device tree is detected, `gaokun3-el2` prints a diagnostic message, restores all UEFI hooks and resources, pauses briefly, and returns to the boot manager menu.

## 5. Post-Boot Verification

After cold-booting the EL2 entry on the device, inspect the kernel state:

```sh
dmesg | grep -Ei 'kvm|hyp mode|el2|q6v5|adsp|cdsp|slpi|remoteproc|pcie_smmu'
ls -l /dev/kvm
cat /sys/class/remoteproc/remoteproc*/{name,state}
```

Confirm that:

- Kernel logs show `CPU: All CPU(s) started at EL2` and `kvm [1]: VHE mode initialized successfully`, and `/dev/kvm` can create an ARM64 VM and execute guest EL1 code;
- `adsp`, `cdsp` (`nsp0`), and `slpi` remoteproc devices attach and report `attached`, with FastRPC and GPR services registered;
- `14f80000.iommu` (SMMUv3) and `15000000.iommu` (SMMUv2) are online with NVMe and WCN6855 attached to their IOMMU groups;
- Physical speakers and built-in microphone, GPU and Iris hardware video encode/decode, fingerprint reader, camera enumeration, WCN6855 Wi-Fi/Bluetooth, EC/USB-C, and `s2idle` suspend/resume work normally.

## 6. Known Platform Limits & Expected Log Messages

- In EL2 mode without QHEE, ADSP/CDSP/SLPI are started before `ExitBootServices()` and attached read-only (`qcom,broken-reset`, state `attached`). If a DSP crashes at runtime, it cannot be hot-restarted and requires a full reboot.
- The following `dmesg` messages are expected or non-blocking on EL2 and do not indicate broken functionality:
  - `arch_timer: [Firmware Bug]: VHE-capable CPU without EL2 virtual timer interrupt` and `psci: [Firmware Bug]: failed to set PC mode: -3`: firmware quirks handled automatically via `hyp-phys` and OSI fallbacks; KVM VHE is unaffected.
  - `msm` logging `Zap shader not enabled - using SECVID_TRUST_CNTL instead`: expected GPU initialization path with `zap-shader` disabled in the EL2 device tree.
  - `qcom_q6v5_pas ... failed to get shutdown_state: -22`: routine message during SLPI/CDSP attach right before both transition to `attached`.
  - Occasional single boot-time `qcom-apm gprsvc` opcode timeout or transient `[dpu error]vblank timeout: 400000` during operation, without observed functional breakage.
- `tcblaunch-gaokun3` and `linux-firmware-gaokun3` are proprietary (`unfree`) and must not be uploaded to public binary caches.
- See also the Chinese guide: [docs/el2_kvm_guide_zh.md](el2_kvm_guide_zh.md).
