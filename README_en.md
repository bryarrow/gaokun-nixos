# Gaokun NixOS

[简体中文](README.md) | English

NixOS support for the Huawei MateBook E Go 2023 (`gaokun3`).

This repository provides NixOS support for the Huawei MateBook E Go 2023 (codename `gaokun3`, Qualcomm Snapdragon 8cx Gen 3 / SC8280XP), including desktop kernel packaging, model-specific firmware, AudioReach topology, ALSA UCM2 configuration, device utilities, fingerprint and camera userspace stacks, a standalone EL2 EFI application, `nixos-hardware`-style hardware profiles, and an installation image.

## Features

- Provides the `gaokun3.nixosModules.gaokun3` base hardware profile (boots at EL1 by default).
- Provides the `gaokun3.nixosModules.gaokun3-el2` hardware profile to boot NixOS at EL2 via a standalone EFI application for KVM hardware virtualization (verified on hardware with `systemd-boot`).
- Builds the kernel from pinned desktop commits of [gaokun3/linux](https://github.com/gaokun3/linux).
- Provides model-specific firmware (`linux-firmware-gaokun3`) and a separately licensed BSD-3-Clause AudioReach audio topology (`audioreach-topology-gaokun3`).
- Includes a per-device Bluetooth NVM address patcher (`patch-nvm-bdaddr`), a Rust/GTK4 touchscreen parameter tuner (`touchscreen-tuner`), and ALSA UCM2 configuration (`alsa-ucm-conf-gaokun3`).
- Provides fingerprint support based on [gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun), a Qualcomm CAMSS/IFE (`qcom-ife`) hardware ISP camera stack based on [gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun), and an SLPI/SSC ambient light and orientation sensor stack (`hexagonrpc-gaokun3`, `libssc-gaokun3`, `iio-sensor-proxy-gaokun3`).
- Provides an `aarch64-linux` `systemd-boot` installation image configured with the required kernel, device tree, and kernel command line.

## Quick Start

Add this repository as a flake input and import the base hardware profile:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    gaokun3.url = "github:gaokun3/gaokun-nixos";
  };

  outputs =
    { nixpkgs, gaokun3, ... }:
    {
      nixosConfigurations.ego = nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        modules = [
          gaokun3.nixosModules.gaokun3
          # Your remaining NixOS modules (boot manager, filesystems, etc.)
        ];
      };
    };
}
```

Importing `gaokun3.nixosModules.gaokun3` automatically configures the kernel, device tree, kernel command line, firmware, initrd modules, ALSA UCM2, camera userspace stack, SLPI sensor stack, and Bluetooth NVM preparation services. The hardware profiles never configure `boot.loader.*`; boot manager selection remains in your system configuration.

### Notes

- Both `linux-firmware-gaokun3` (vendor firmware fetched from Windows Update) and `tcblaunch-gaokun3` (Microsoft-signed Secure Launch binary fetched from the Microsoft Public Symbol Server, required only for EL2) are not publicly redistributable and are marked `unfree`. You must explicitly allow them in your configuration (the base EL1 profile does not require `tcblaunch-gaokun3`):

```nix
nixpkgs.config.allowUnfreePredicate =
  pkg:
  builtins.elem (lib.getName pkg) [
    "linux-firmware-gaokun3"
    "tcblaunch-gaokun3"
  ];
```

- Overridable defaults in the base profile use `lib.mkDefault` (the EL2 profile uses `lib.mkOverride 900` for kernel packages and device tree name so normal user assignments at priority `100` still override them).
- The kernel is built against the `nixpkgs` pinned in this flake. Do not set `gaokun3.inputs.nixpkgs.follows` unless you intend to rebuild the kernel locally.
- If you set `nixpkgs.pkgs` directly, apply `gaokun3.overlays.default` to that package set yourself.

## Installation

The installation image extends the official NixOS minimal ISO with the gaokun3 kernel, device tree, kernel command line, and a `systemd-boot` EFI boot image:

```bash
nix build github:gaokun3/gaokun-nixos#installer-iso
sudo dd if=result/iso/nixos-gaokun3.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

`dd` overwrites the target disk without prompting. See the [NixOS Installation Manual](https://nixos.org/manual/nixos/stable/#sec-installation-manual) for the full installation procedure.

## NixOS Hardware Profiles

| Flake module | Description |
| --- | --- |
| `nixosModules.gaokun3` | Base hardware profile providing the defaults needed to boot and operate at EL1. |
| `nixosModules.gaokun3-el2` | Adds the standalone EL2 EFI application and EL2 device tree on top of the base profile; already imports `gaokun3`. |
| `nixosModules.default` | Alias for `nixosModules.gaokun3`. |

### Overriding Defaults

The profiles only set standard NixOS options and do not introduce custom toggles such as `hardware.gaokun3.enable`. Override standard options directly when needed:

```nix
boot.kernelPackages = pkgs.linuxPackages_gaokun3;
hardware.deviceTree.name = "qcom/sc8280xp-huawei-gaokun3.dtb";
hardware.firmware = [
  pkgs.audioreach-topology-gaokun3
  pkgs.linux-firmware-gaokun3
];
services.pipewire.package = pkgs.pipewire;
hardware.sensor.iio.enable = false;
environment.etc."libcamera/configuration.yaml".text = ''
  version: 1
'';
```

## EL2

By default, Linux boots at EL1 with Qualcomm QHEE acting as the EL2 hypervisor. To boot at EL2 for KVM hardware virtualization, import `gaokun3.nixosModules.gaokun3-el2` (keeping EL1 as the default and adding EL2 as a NixOS `specialisation` is recommended):

```nix
modules = [
  gaokun3.nixosModules.gaokun3-el2
];
```

The EL2 profile uses a standalone ARM64 EFI application (`gaokun3-el2`) sharing the same `linux-gaokun3` kernel as EL1. It does not depend on global UEFI driver loading or `boot.loader.systemd-boot.extraFiles`: the boot manager only launches the EFI application, which verifies the EL2 device tree, preloads the DSP coprocessors, performs Secure Launch, and boots Linux. For GRUB, Limine, or direct UEFI boot, chainload `config.system.build.gaokun3El2Efi`.

The `gaokun3-el2` wrapped `Image` path via `systemd-boot` has been verified on a physical Huawei MateBook E Go 2023 (KVM VHE hardware virtualization, SMMUv3/v2, ADSP/CDSP/SLPI attach, physical speakers and built-in microphone, GPU and Iris hardware video encode/decode, fingerprint reader, camera enumeration, WCN6855 Wi-Fi/Bluetooth, EC/USB-C/input, and `s2idle` suspend/resume all work). The self-contained `gaokun3El2Efi` chainload path for GRUB/Limine has not yet been separately tested. Keeping an EL1 fallback entry via `specialisation` is still recommended. See [docs/el2_kvm_guide_en.md](docs/el2_kvm_guide_en.md) (Chinese: [docs/el2_kvm_guide_zh.md](docs/el2_kvm_guide_zh.md)).

## Hardware Support

Core hardware functionality on EL1 has been verified on device:

- Display, backlight, and portrait rotation (see [docs/TODO.md](docs/TODO.md) for the known cold-boot backlight restore issue)
- Himax HX83121A touchscreen and GTK4 parameter tuner (`touchscreen-tuner`)
- WSA8835 speakers, WCD938x codec, AudioReach topology, and ALSA UCM2 configuration
- WCN6855 Wi-Fi and Bluetooth (including WoWLAN before suspend and per-device Bluetooth NVM patching)
- EC battery, lid state, thermal reporting, and USB-C/UCSI
- NVMe storage, USB, and DisplayPort output
- Front and rear cameras with the `libcamera-gaokun3` hardware ISP (`qcom-ife`) stack (rear `s5k3l6` autofocus is currently unavailable, matching upstream `gaokun3/libcamera-gaokun`)
- Goodix GDIX5125 / FocalTech FTE7001 fingerprint reader (`libfprint-gaokun3`)
- Qualcomm IRIS hardware video encode/decode
- SLPI/SSC ambient light (TCS3701, auto-brightness) and accelerometer (SH3001, orientation) userspace stack (`hexagonrpc-gaokun3`, `libssc-gaokun3`, `iio-sensor-proxy-gaokun3`; not yet verified on hardware)
- Optional EL2 boot (`nixosModules.gaokun3-el2`; verified with `systemd-boot` for KVM VHE hardware virtualization, DSP preload, audio, GPU/Iris codec, fingerprint, Wi-Fi/Bluetooth, and `s2idle` suspend/resume)

Open issues (including occasional EL1 stage-2 hard resets during boot, cold-boot backlight restore failure, and rear camera autofocus) are tracked in [docs/TODO.md](docs/TODO.md).

## Fingerprint & Camera

### Fingerprint

On `aarch64-linux`, `overlays.default` overrides `pkgs.libfprint` with `libfprint-gaokun3` so standard `services.fprintd` and GDM use the `gaokun3_fpcmd` driver. The base profile does not enable `fprintd` or alter PAM policies by default. Once enabled, it automatically symlinks `/vendor/firmware/fingerpr.mbn` and `/vendor/firmware/gaokun3-goodix-cfg.bin` via `systemd.tmpfiles.rules` and injects the required environment variable and `DeviceAllow` entries into `fprintd.service`:

```nix
services.fprintd.enable = true;
# Optionally test fprintd-enroll and fprintd-verify before enabling PAM integration.
services.fprintd.enablePam = false;
```

If a kernel update changes the `gpiochip` number for `f100000.pinctrl`, see [pkgs/libfprint-gaokun3/README.md](pkgs/libfprint-gaokun3/README.md) to override `FP_GAOKUN3_GPIOCHIP` and `DeviceAllow`.

### Camera

The base profile installs `/etc/libcamera/configuration.yaml` (preferring the `qcom-ife` hardware ISP pipeline and falling back to `simple`) and defaults `services.pipewire.package` and `services.pipewire.wireplumber.package` to dedicated builds linked against `libcamera-gaokun3`, enabling PipeWire camera access without busting the upstream binary cache for desktop packages.

Enable standard PipeWire in your configuration:

```nix
services.pipewire.enable = true;
```

To use the `cam` CLI (for example `cam -l`), add `pkgs.libcamera-gaokun3` to `environment.systemPackages`. Front and rear camera imaging, auto-exposure, and auto white balance work on hardware; autofocus on the rear `s5k3l6` camera is currently unavailable (matching upstream `gaokun3/libcamera-gaokun`). See [pkgs/libcamera-gaokun3/README.md](pkgs/libcamera-gaokun3/README.md) for details.

## Kernel

The kernel is built with nixpkgs's `buildLinux` from pinned desktop commits of [gaokun3/linux](https://github.com/gaokun3/linux), which maintains the Linux kernel, device trees, and board configuration.

This repository does not maintain a kernel patch queue. [pkgs/linux-gaokun3/pins.nix](pkgs/linux-gaokun3/pins.nix) records the immutable commit, source version, desktop package revision, `LOCALVERSION`, and source hash. The kernel package combines the upstream `gaokun3_defconfig`, nixpkgs's common kernel config, and the reviewed config delta in [pkgs/linux-gaokun3/config/default.nix](pkgs/linux-gaokun3/config/default.nix).

## Packages

| Package | License | Description |
| --- | --- | --- |
| `linux-gaokun3` | `GPL-2.0-only` | Desktop kernel built from a pinned `gaokun3/linux` tree. |
| `linuxPackages_gaokun3` | `GPL-2.0-only` | Kernel package set exposed via `overlays.default`. |
| `linux-firmware-gaokun3` | `unfree` | Model-specific firmware fetched from Windows Update (DSP, SLPI sensor data, and fingerprint firmware; non-redistributable). |
| `audioreach-topology-gaokun3` | `BSD-3-Clause` | SC8280XP AudioReach audio topology from `linux-firmware` (`LICENCE.linaro`). |
| `alsa-ucm-conf-gaokun3` | `BSD-3-Clause`, `GPL-2.0-only` | ALSA UCM2 configuration for onboard audio. |
| `patch-nvm-bdaddr` | `GPL-2.0-only` | Per-device QCA WCN6855 Bluetooth NVM address patcher. |
| `touchscreen-tuner` | `GPL-2.0-only` | Rust/GTK4 parameter tuner for the Himax HX83121A touchscreen driver. |
| `libfprint-gaokun3` | `LGPL-2.1-or-later` | `libfprint` build with the `gaokun3_fpcmd` fingerprint driver. |
| `libcamera-gaokun3` | `LGPL-2.1-or-later`, `GPL-2.0-or-later`, `Apache-2.0` | `libcamera` build with the Qualcomm CAMSS/IFE (`qcom-ife`) hardware ISP pipeline. |
| `pipewire-gaokun3` | `MIT` | PipeWire build linked against `libcamera-gaokun3`. |
| `wireplumber-gaokun3` | `MIT` | WirePlumber build linked against `pipewire-gaokun3`. |
| `hexagonrpc-gaokun3` | `GPL-3.0-only` | `hexagonrpc` build with the SLPI path CR-stripping patch. |
| `libssc-gaokun3` | `GPL-3.0-only` | `libssc` build with TCS3701 continuous ambient light and SLPI retry patches. |
| `iio-sensor-proxy-gaokun3` | `GPL-3.0` | `iio-sensor-proxy` build linked against `libssc-gaokun3` with the SSC accelerometer udev rule. |
| `tcblaunch-gaokun3` | `unfree` | Microsoft-signed `tcblaunch.exe` fetched from the Microsoft Public Symbol Server (non-redistributable). |
| `gaokun3-el2` | `GPL-2.0-only` | Open-source standalone EL2 EFI application stub and wrapper tool (`gaokun3-el2-wrap`). |
| `gaokun3` | `GPL-2.0-only` | Default documentation stub package used by bare `nix build`. |
| `installer-iso` | Combined image | NixOS `aarch64-linux` installation image (`nixos-gaokun3.iso`). |

The flake also exposes `overlays.default`, `nixosModules.gaokun3`, `nixosModules.gaokun3-el2`, `nixosModules.default`, `devShells`, `formatter`, and `checks`.

## Repository Layout

```text
.
├── flake.nix                  # Flake entry point: inputs, packages, overlays, nixosModules, devShells, formatter, checks
├── flake.lock
├── LICENSE                    # GPL-2.0-only license text for original code in this repository
├── README.md                  # Chinese user entry point
├── README_en.md               # English user entry point
├── AGENTS.md                  # Repository boundaries, workflow, and conventions
├── pkgs/                      # Nix packages for kernel, firmware, tools, and userspace stacks
│   ├── linux-gaokun3/         # Kernel package (pins.nix and config/ delta)
│   ├── linux-firmware-gaokun3/# Model-specific firmware (Windows Update FE3 fixed-output)
│   ├── audioreach-topology-gaokun3/ # SC8280XP AudioReach topology (BSD-3-Clause)
│   ├── alsa-ucm-conf-gaokun3/ # ALSA UCM2 configuration for onboard audio
│   ├── patch-nvm-bdaddr/      # Per-device Bluetooth NVM patcher
│   ├── touchscreen-tuner/     # Rust/GTK4 touchscreen parameter tuner and privileged helper
│   ├── libfprint-gaokun3/     # Fingerprint library (libfprint)
│   ├── libcamera-gaokun3/     # Camera library with Qualcomm CAMSS/IFE (qcom-ife) ISP
│   ├── pipewire-gaokun3/      # PipeWire linked against libcamera-gaokun3
│   ├── wireplumber-gaokun3/   # WirePlumber linked against pipewire-gaokun3
│   ├── hexagonrpc-gaokun3/    # SLPI FastRPC file server with CR-stripping patch
│   ├── libssc-gaokun3/        # Qualcomm SSC library with TCS3701/SLPI patches
│   ├── iio-sensor-proxy-gaokun3/ # Sensor D-Bus proxy linked against libssc-gaokun3 and udev rule
│   ├── tcblaunch-gaokun3/     # Microsoft-signed legacy tcblaunch.exe (unfree)
│   ├── gaokun3-el2/           # Standalone EL2 EFI application stub, host tests, and wrapper
│   ├── installer-iso/         # aarch64-linux installation ISO entry point
│   └── gaokun3/               # Default documentation stub package
├── modules/                   # NixOS modules
│   ├── gaokun3.nix            # Base hardware profile: kernel, DTB, cmdline, firmware, services
│   ├── gaokun3-el2.nix        # Imports base profile and wraps the standalone EL2 EFI application
│   └── installer.nix          # Installer-specific module (systemd-boot ESP image)
├── overlays/
│   └── default.nix            # Exposes project packages and kernelPackages in nixpkgs
├── checks/
│   └── default.nix            # Evaluation, overlay, profile, host-test, link, and build checks
└── docs/
    ├── README.md              # Documentation index
    ├── TODO.md                # Open tasks and known hardware issues
    ├── el2_kvm_guide_zh.md    # EL2 / KVM Guide (Chinese)
    ├── el2_kvm_guide_en.md    # EL2 / KVM Guide (English)
    ├── awesome_gaokun3_zh.md  # Awesome Gaokun3 (Chinese)
    ├── awesome_gaokun3_en.md  # Awesome Gaokun3 (English)
    └── dev/                   # Developer architecture, EL2 design, and licensing docs
        ├── architecture.md
        ├── el2.md
        └── licensing.md
```

## Development

```bash
nix flake check --no-build   # Evaluation only
nix flake check              # Run checks (builds all packages on aarch64-linux)
nix develop                  # Enter default development shell
nix fmt                      # Format Nix files
nix build .#linux-gaokun3
nix run nixpkgs#lychee -- --offline --include-fragments --no-progress .
```

On `aarch64-linux`, `nix flake check` evaluates flake outputs, overlay, and NixOS profiles and builds all packages; on `x86_64-linux`, it runs evaluation checks, EL2 host unit tests, and documentation link checks without building aarch64 artifacts. Current checks include `eval`, `overlay`, `module-gaokun3`, `module-fprintd`, `module-overrides`, `module-gaokun3-el2`, `module-installer`, `gaokun3-el2-host-tests`, `documentation-links`, plus `aarch64-linux`-only `gaokun3-el2`, `initrd-modules`, `installer-wiring`, `libfprint-gaokun3`, `libcamera-gaokun3`, `sensors-stack`, `touchscreen-tuner`, and `package-builds`.

Linux kernel, device tree, and board support changes belong in [gaokun3/linux](https://github.com/gaokun3/linux). Nix packaging, module behavior, and distribution integration are handled in this repository.

## Documentation

- [Documentation Index](docs/README.md)
- [EL2 / KVM Guide (English)](docs/el2_kvm_guide_en.md) / [EL2 / KVM使用指南（中文）](docs/el2_kvm_guide_zh.md)
- [Awesome Gaokun3 (English)](docs/awesome_gaokun3_en.md) / [Awesome Gaokun3（中文）](docs/awesome_gaokun3_zh.md)
- [Architecture Overview (zh)](docs/dev/architecture.md) · [EL2 Architecture (zh)](docs/dev/el2.md) · [Licensing & Provenance (zh)](docs/dev/licensing.md)
- [Open Tasks & Known Issues (zh)](docs/TODO.md)

## Acknowledgments

This project builds on the work of many upstream projects and open-source communities:

- **`gaokun3` community and upstream repositories**: [gaokun3/linux](https://github.com/gaokun3/linux) for the desktop Linux kernel, device trees, and board support; [gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun) and [gaokun3/fprintd-gaokun-config](https://github.com/gaokun3/fprintd-gaokun-config) for the Goodix/FocalTech fingerprint driver and service wiring; [gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun) and [gaokun3/libcamera-gaokun-config](https://github.com/gaokun3/libcamera-gaokun-config) for the Qualcomm CAMSS/IFE hardware ISP camera stack; and [gaokun3/macos](https://github.com/gaokun3/macos) for the Huawei BIOS 2.15/9.01 EL2 Secure Launch and ADSP preload safety invariants and reference implementations.
- **Qualcomm ARM64 EL2 / UEFI ecosystem**: [TravMurav/slbounce](https://github.com/TravMurav/slbounce) for the open-source Qualcomm Secure Launch implementation; [stephan-gh/qebspil](https://github.com/stephan-gh/qebspil) for pre-`ExitBootServices()` remoteproc PIL loading; and [ncroxon/gnu-efi](https://github.com/ncroxon/gnu-efi) and [dgibson/dtc](https://github.com/dgibson/dtc) (`libfdt`) for UEFI headers and FDT parsing support.
- **Early MateBook E Go Linux community and firmware tools**: [whitelewi1-ctrl/matebook-e-go-linux](https://github.com/whitelewi1-ctrl/matebook-e-go-linux) for the SC8280XP ALSA UCM2 entry configuration and early Linux bring-up work; and [matebook-e-go/UUPMediaCreator](https://github.com/matebook-e-go/UUPMediaCreator) (Gustave Monce and Contributors) whose Windows Update FE3 SOAP request structure is adapted in `fetch-uup.py`.
- **Upstream kernel, firmware, and distribution communities**: Linux kernel ARM64 / Qualcomm (`linux-arm-msm`) and ThinkPad X13s (SC8280XP) mainline contributors for foundational SC8280XP platform support; Linaro and [`linux-firmware`](https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git) for the redistributable SC8280XP AudioReach audio topology and WCN6855 firmware; and the [NixOS / Nixpkgs](https://github.com/NixOS/nixpkgs) community for `buildLinux`, `nixos-hardware` conventions, and userspace packaging infrastructure.

## License

Original code in this repository (including Nix expressions, NixOS hardware profiles, overlays, checks, `patch-nvm-bdaddr`, `touchscreen-tuner`, repository scripts, and documentation) is licensed under the **GNU General Public License v2.0 only (`GPL-2.0-only`)**. See [LICENSE](LICENSE) for the full text.

Third-party open-source components and proprietary binaries retain their own copyrights and license terms and are not covered by the repository-level license:

- Third-party open-source packages (`linux-gaokun3`, `audioreach-topology-gaokun3`, `alsa-ucm-conf-gaokun3`, `libfprint-gaokun3`, `libcamera-gaokun3`, `hexagonrpc-gaokun3`, `libssc-gaokun3`, `iio-sensor-proxy-gaokun3`, `gaokun3-el2`, and the `UUPMediaCreator`-derived SOAP requests in `fetch-uup.py`) follow their respective upstream licenses, with license texts preserved alongside the sources or packages.
- Proprietary firmware and signed binaries (`linux-firmware-gaokun3` and `tcblaunch-gaokun3`) are marked `unfree`; they may only be enabled and built locally by the user and must not be publicly redistributed or uploaded to public binary caches.

For the complete per-package license and provenance matrix, see [docs/dev/licensing.md](docs/dev/licensing.md).
