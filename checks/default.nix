{
  self,
  system,
  nixpkgs,
  pkgs,
}:
let
  inherit (pkgs) lib;

  isAarch64 = system == "aarch64-linux";
  installerExcludedPackages = [
    "gaokun3-el2"
    "hexagonrpc-gaokun3"
    "iio-sensor-proxy-gaokun3"
    "libcamera-gaokun3"
    "libfprint-gaokun3"
    "libssc-gaokun3"
    "pipewire-gaokun3"
    "tcblaunch-gaokun3"
    "touchscreen-tuner"
    "wireplumber-gaokun3"
  ];

  # 所有模块检查都在目标架构上评估；checks.x86_64-linux 只是为
  # 开发机提供同样的评估检查，不构建 aarch64 产物。
  # 这里不自动导入基础 profile，由各个 config 显式选择要验证的入口。
  nixosForWithUnfree =
    allowedUnfree: modules:
    nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        {
          nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) allowedUnfree;
        }
      ]
      ++ modules;
    };

  nixosFor = nixosForWithUnfree [ "linux-firmware-gaokun3" ];
  nixosForEl2 = nixosForWithUnfree [
    "linux-firmware-gaokun3"
    "tcblaunch-gaokun3"
  ];

  baseConfig = nixosFor [ self.nixosModules.gaokun3 ];
  fprintdConfig = nixosFor [
    self.nixosModules.gaokun3
    { services.fprintd.enable = true; }
  ];
  el2Config = nixosForEl2 [ self.nixosModules.gaokun3-el2 ];
  el2BuildConfig = nixosForEl2 [
    self.nixosModules.gaokun3-el2
    {
      fileSystems."/" = {
        device = "/dev/disk/by-label/nixos";
        fsType = "ext4";
      };
      boot.loader.systemd-boot.enable = true;
      system.stateVersion = "25.11";
    }
  ];
  el2OverrideConfig = nixosForEl2 [
    self.nixosModules.gaokun3-el2
    {
      hardware.deviceTree.name = "qcom/custom-el2.dtb";
      boot.kernelPackages = nixpkgs.legacyPackages.aarch64-linux.linuxPackagesFor projectKernel;
    }
  ];
  el2SpecialisationConfig = nixosForEl2 [
    self.nixosModules.gaokun3
    {
      fileSystems."/" = {
        device = "/dev/disk/by-label/nixos";
        fsType = "ext4";
      };
      boot.loader.systemd-boot.enable = true;
      services.fprintd.enable = true;
      system.stateVersion = "25.11";
      specialisation.el2.configuration = {
        system.nixos.tags = [ "el2" ];
        imports = [ self.nixosModules.gaokun3-el2 ];
      };
    }
  ];
  overrideConfig = nixosFor [
    self.nixosModules.gaokun3
    {
      hardware.deviceTree.name = "qcom/test-gaokun3.dtb";
      services.pipewire.package = nixpkgs.legacyPackages.aarch64-linux.pipewire;
      environment.etc."libcamera/configuration.yaml".text = "version: 1\n";
      hardware.sensor.iio.package = nixpkgs.legacyPackages.aarch64-linux.iio-sensor-proxy;
    }
  ];
  sensorsDisabledConfig = nixosFor [
    self.nixosModules.gaokun3
    { hardware.sensor.iio.enable = false; }
  ];

  expectedPackageNames = [
    "linux-gaokun3"
    "linux-firmware-gaokun3"
    "audioreach-topology-gaokun3"
    "alsa-ucm-conf-gaokun3"
    "patch-nvm-bdaddr"
    "touchscreen-tuner"
    "libfprint-gaokun3"
    "libcamera-gaokun3"
    "pipewire-gaokun3"
    "wireplumber-gaokun3"
    "hexagonrpc-gaokun3"
    "libssc-gaokun3"
    "iio-sensor-proxy-gaokun3"
    "tcblaunch-gaokun3"
    "gaokun3-el2"
    "installer-iso"
    "gaokun3"
  ];

  expectedOverlayNames = [
    "linuxPackages_gaokun3"
    "linux-firmware-gaokun3"
    "audioreach-topology-gaokun3"
    "alsa-ucm-conf-gaokun3"
    "patch-nvm-bdaddr"
    "touchscreen-tuner"
    "libfprint-gaokun3"
    "libfprint"
    "libcamera-gaokun3"
    "pipewire-gaokun3"
    "wireplumber-gaokun3"
    "hexagonrpc-gaokun3"
    "libssc-gaokun3"
    "iio-sensor-proxy-gaokun3"
    "tcblaunch-gaokun3"
    "gaokun3-el2"
  ];

  packagesForAarch64 = self.packages.aarch64-linux;
  overlayPkgs = nixpkgs.legacyPackages.aarch64-linux.extend self.overlays.default;
  doubleOverlayPkgs = overlayPkgs.extend self.overlays.default;

  projectKernel = packagesForAarch64.linux-gaokun3;
  touchscreenTuner = packagesForAarch64.touchscreen-tuner;
  libfprintPkg = packagesForAarch64.libfprint-gaokun3;
  libcameraPkg = packagesForAarch64.libcamera-gaokun3;
  pipewirePkg = packagesForAarch64.pipewire-gaokun3;
  wireplumberPkg = packagesForAarch64.wireplumber-gaokun3;
  hexagonrpcPkg = packagesForAarch64.hexagonrpc-gaokun3;
  libsscPkg = packagesForAarch64.libssc-gaokun3;
  iioSensorProxyPkg = packagesForAarch64.iio-sensor-proxy-gaokun3;
  firmwarePkg = packagesForAarch64.linux-firmware-gaokun3;
  installerPkg = packagesForAarch64.installer-iso;
  installerConfig = installerPkg.passthru.installer;
  installerSystem = installerConfig.config;

  commonKernelParams = [
    "console=tty0"
    "iommu.passthrough=0"
    "iommu.strict=0"
    "printk.devkmsg=on"
    "deferred_probe_timeout=10"
    "fw_devlink.sync_state=timeout"
    "clk_ignore_unused"
    "pd_ignore_unused"
    "arm64.nopauth"
    "efi=noruntime"
    "efi_pstore.pstore_disable=1"
    "fbcon=rotate:1"
    "usbhid.quirks=0x12d1:0x10b8:0x21000000"
    "himax_hx83121a_spi.disable_pressure=0"
    "snd_usb_audio.index=-2,-2,-2,-2"
  ];

  installerKernelDir = baseNameOf (toString installerSystem.boot.kernelPackages.kernel);
  installerInitrdDir = baseNameOf (toString installerSystem.system.build.initialRamdisk);
  installerDeviceTreeDir = baseNameOf (toString installerSystem.hardware.deviceTree.package);
  installerToplevel = builtins.unsafeDiscardStringContext (
    toString installerSystem.system.build.toplevel
  );

  kernelMatches =
    config:
    let
      kernel = config.config.boot.kernelPackages.kernel;
    in
    kernel.version == projectKernel.version && kernel.modDirVersion == projectKernel.modDirVersion;

  mkCheck =
    name: condition: detail: text:
    if condition then
      pkgs.writeText "gaokun3-check-${name}" text
    else
      throw "gaokun3 checks: ${name}: ${detail}";

  evalCheck =
    mkCheck "eval"
      (
        lib.all (name: packagesForAarch64 ? ${name}) expectedPackageNames
        && !(packagesForAarch64 ? linux-gaokun3-el2)
        && packagesForAarch64.default.name == packagesForAarch64.gaokun3.name
        && builtins.isFunction self.overlays.default
        && lib.all (name: self.nixosModules ? ${name}) [
          "gaokun3"
          "gaokun3-el2"
          "default"
        ]
      )
      "flake 输出不符合预期"
      ''
        packages: ${lib.concatStringsSep ", " expectedPackageNames}
        nixosModules: gaokun3, gaokun3-el2, default
      '';

  overlayCheck =
    mkCheck "overlay"
      (
        lib.all (name: overlayPkgs ? ${name}) expectedOverlayNames
        && !(overlayPkgs ? gaokun3)
        && !(overlayPkgs ? linux-gaokun3-el2)
        && overlayPkgs.linuxPackages_gaokun3.kernel.drvPath == projectKernel.drvPath
        && overlayPkgs.libfprint.drvPath == libfprintPkg.drvPath
        && overlayPkgs.libcamera-gaokun3.drvPath == libcameraPkg.drvPath
        && overlayPkgs.pipewire-gaokun3.drvPath == pipewirePkg.drvPath
        && overlayPkgs.wireplumber-gaokun3.drvPath == wireplumberPkg.drvPath
        && overlayPkgs.hexagonrpc-gaokun3.drvPath == hexagonrpcPkg.drvPath
        && overlayPkgs.libssc-gaokun3.drvPath == libsscPkg.drvPath
        && overlayPkgs.iio-sensor-proxy-gaokun3.drvPath == iioSensorProxyPkg.drvPath
        && overlayPkgs.hexagonrpc.drvPath == nixpkgs.legacyPackages.aarch64-linux.hexagonrpc.drvPath
        && overlayPkgs.libssc.drvPath == nixpkgs.legacyPackages.aarch64-linux.libssc.drvPath
        &&
          overlayPkgs.iio-sensor-proxy.drvPath
          == nixpkgs.legacyPackages.aarch64-linux.iio-sensor-proxy.drvPath
        && overlayPkgs.libcamera.drvPath == nixpkgs.legacyPackages.aarch64-linux.libcamera.drvPath
        && overlayPkgs.pipewire.drvPath == nixpkgs.legacyPackages.aarch64-linux.pipewire.drvPath
        && doubleOverlayPkgs.libfprint.drvPath == libfprintPkg.drvPath
        && doubleOverlayPkgs.fprintd.drvPath == overlayPkgs.fprintd.drvPath
      )
      "aarch64-linux overlay 不符合预期"
      ''
        overlay packages: ${lib.concatStringsSep ", " expectedOverlayNames}
        kernel: ${overlayPkgs.linuxPackages_gaokun3.kernel.name}
        libfprint override: ${overlayPkgs.libfprint.name}
        upstream libcamera/pipewire: preserved
        upstream hexagonrpc/libssc/iio-sensor-proxy: preserved
      '';

  moduleBaseCheck =
    mkCheck "module-gaokun3"
      (
        baseConfig.config.hardware.deviceTree.enable
        && baseConfig.config.hardware.deviceTree.name == "qcom/sc8280xp-huawei-gaokun3.dtb"
        && kernelMatches baseConfig
        && lib.all (param: builtins.elem param baseConfig.config.boot.kernelParams) commonKernelParams
        && projectKernel.structuredExtraConfig.BT_HCIUART.content.tristate == "m"
        && builtins.elem "hci_uart" baseConfig.config.boot.blacklistedKernelModules
        && builtins.elem "pci-pwrctrl-pwrseq" baseConfig.config.boot.kernelModules
        && builtins.elem "pwrseq-qcom-wcn" baseConfig.config.boot.kernelModules
        && builtins.elem "ath11k_pci" baseConfig.config.boot.kernelModules
        && builtins.elem "lpasscc_sc8280xp" baseConfig.config.boot.kernelModules
        && builtins.elem "snd-soc-sc8280xp" baseConfig.config.boot.kernelModules
        && !baseConfig.config.boot.initrd.includeDefaultModules
        && !baseConfig.config.boot.initrd.systemd.tpm2.enable
        && !baseConfig.config.boot.initrd.allowMissingModules
        && lib.all (module: builtins.elem module baseConfig.config.boot.initrd.availableKernelModules) [
          "hid_generic"
          "nvme"
          "phy-qcom-snps-femto-v2"
          "sd_mod"
          "uas"
          "usb-storage"
          "usbhid"
          "xhci_hcd"
        ]
        && builtins.elem "pwrseq-qcom-wcn" baseConfig.config.boot.initrd.kernelModules
        && builtins.elem "pci-pwrctrl-pwrseq" baseConfig.config.boot.initrd.kernelModules
        && lib.hasInfix "softdep pci-pwrctrl-pwrseq pre: pwrseq-qcom-wcn" baseConfig.config.boot.extraModprobeConfig
        && lib.hasInfix "softdep ath11k_pci pre: qrtr pwrseq-qcom-wcn pci-pwrctrl-pwrseq" baseConfig.config.boot.extraModprobeConfig
        && lib.hasInfix "softdep pinctrl_sc8280xp_lpass_lpi pre: lpasscc_sc8280xp" baseConfig.config.boot.extraModprobeConfig
        && lib.any (
          overlay: overlay.name == "gaokun3-wcn6855-board-variant"
        ) baseConfig.config.hardware.deviceTree.overlays
        && lib.any (
          package: lib.hasPrefix "linux-firmware-gaokun3" (package.name or "")
        ) baseConfig.config.hardware.firmware.paths
        && lib.any (
          package: lib.hasPrefix "audioreach-topology-gaokun3" (package.name or "")
        ) baseConfig.config.hardware.firmware.paths
        && baseConfig.config.environment.sessionVariables ? ALSA_CONFIG_UCM2
        && !baseConfig.config.services.fprintd.enable
        && !(baseConfig.config.systemd.services ? fprintd)
        && baseConfig.config.environment.etc ? "libcamera/configuration.yaml"
        && lib.hasInfix "qcom-ife" baseConfig.config.environment.etc."libcamera/configuration.yaml".text
        && lib.hasInfix "simple" baseConfig.config.environment.etc."libcamera/configuration.yaml".text
        && baseConfig.config.services.pipewire.package.drvPath == pipewirePkg.drvPath
        && baseConfig.config.services.pipewire.wireplumber.package.drvPath == wireplumberPkg.drvPath
        && baseConfig.config.systemd.services ? patch-nvm-bdaddr
        && !baseConfig.config.systemd.services.patch-nvm-bdaddr.restartIfChanged
        && baseConfig.config.systemd.services.patch-nvm-bdaddr.serviceConfig.RemainAfterExit
        && baseConfig.config.systemd.services ? gaokun3-load-hci-uart
        && !baseConfig.config.systemd.services.gaokun3-load-hci-uart.restartIfChanged
        && baseConfig.config.systemd.services.gaokun3-load-hci-uart.serviceConfig.RemainAfterExit
        && baseConfig.config.hardware.sensor.iio.enable
        && baseConfig.config.hardware.sensor.iio.package.drvPath == iioSensorProxyPkg.drvPath
        && builtins.elem "fastrpc" baseConfig.config.boot.kernelModules
        && builtins.elem "hid-sensor-hub" baseConfig.config.boot.initrd.availableKernelModules
        && baseConfig.config.users.users.fastrpc.group == "fastrpc"
        && lib.hasInfix "KERNEL==\"fastrpc-*\"" baseConfig.config.services.udev.extraRules
        && baseConfig.config.systemd.services ? hexagonrpcd
        && !baseConfig.config.systemd.services.hexagonrpcd.restartIfChanged
        && baseConfig.config.systemd.services.hexagonrpcd.unitConfig.X-OnlyManualStart
        && baseConfig.config.systemd.services.iio-sensor-proxy.serviceConfig.TimeoutStartSec == 120
        &&
          baseConfig.config.systemd.services.hexagonrpcd.serviceConfig.ExecStart
          == "${lib.getExe hexagonrpcPkg} -f /dev/fastrpc-sdsp -d sdsp -s -R ${firmwarePkg}/share/gaokun3/hexagonrpcd-root"
        && builtins.elem "iio-sensor-proxy.service" baseConfig.config.systemd.services.hexagonrpcd.before
        && lib.any (lib.hasPrefix "L+ /lib/firmware ") baseConfig.config.systemd.tmpfiles.rules
        && !(lib.any (lib.hasPrefix "L+ /vendor/firmware/") baseConfig.config.systemd.tmpfiles.rules)
        && !(baseConfig.options.hardware ? gaokun3)
      )
      "基础 profile 的默认配置不符合预期"
      ''
        kernel package: ${baseConfig.config.boot.kernelPackages.kernel.name}
        BT_HCIUART: module required
        deviceTree: qcom/sc8280xp-huawei-gaokun3.dtb
        common gaokun3 kernel command line: required
        Bluetooth NVM service: required
        hci_uart blacklist: required
        WCN6855 firmware and ath11k boot wiring: required
        initrd default modules: disabled; missing modules: disallowed
        initrd TPM2 support: disabled
        initrd storage and input modules: required
        AudioReach topology, UCM2 and LPASS modules: required
        fprintd: disabled by default without drop-in unit
        libcamera configuration: qcom-ife with simple fallback
        PipeWire and WirePlumber packages: gaokun3 camera builds by default
        firmware fallback directory: required
        SLPI sensors: iio-sensor-proxy-gaokun3 and read-only hexagonrpcd by default
        gaokun3 custom option: absent
      '';

  moduleFprintdCheck =
    mkCheck "module-fprintd"
      (
        fprintdConfig.config.services.fprintd.enable
        && fprintdConfig.config.services.fprintd.package.drvPath == overlayPkgs.fprintd.drvPath
        &&
          fprintdConfig.config.systemd.services.fprintd.environment.FP_GAOKUN3_FPCMD == "/dev/gaokun3_fpcmd"
        && builtins.elem "/dev/gaokun3_fpcmd rw" fprintdConfig.config.systemd.services.fprintd.serviceConfig.DeviceAllow
        && builtins.elem "/dev/gpiochip4 rw" fprintdConfig.config.systemd.services.fprintd.serviceConfig.DeviceAllow
        && lib.any (lib.hasPrefix "L+ /vendor/firmware/fingerpr.mbn ") fprintdConfig.config.systemd.tmpfiles.rules
        && lib.any (lib.hasPrefix "L+ /vendor/firmware/gaokun3-goodix-cfg.bin ") fprintdConfig.config.systemd.tmpfiles.rules
      )
      "启用 fprintd 后的 gaokun3 配置不符合预期"
      ''
        fprintd package: ${fprintdConfig.config.services.fprintd.package.name}
        FP_GAOKUN3_FPCMD: ${fprintdConfig.config.systemd.services.fprintd.environment.FP_GAOKUN3_FPCMD}
        DeviceAllow: /dev/gaokun3_fpcmd rw, /dev/gpiochip4 rw
        firmware links: /vendor/firmware/fingerpr.mbn, /vendor/firmware/gaokun3-goodix-cfg.bin
      '';

  moduleOverrideCheck =
    mkCheck "module-overrides"
      (
        overrideConfig.config.hardware.deviceTree.name == "qcom/test-gaokun3.dtb"
        &&
          overrideConfig.config.services.pipewire.package.drvPath
          == nixpkgs.legacyPackages.aarch64-linux.pipewire.drvPath
        && overrideConfig.config.environment.etc."libcamera/configuration.yaml".text == "version: 1\n"
        &&
          overrideConfig.config.hardware.sensor.iio.package.drvPath
          == nixpkgs.legacyPackages.aarch64-linux.iio-sensor-proxy.drvPath
        && !sensorsDisabledConfig.config.hardware.sensor.iio.enable
        && !(sensorsDisabledConfig.config.systemd.services ? hexagonrpcd)
        && !(builtins.elem "fastrpc" sensorsDisabledConfig.config.boot.kernelModules)
        && !(sensorsDisabledConfig.config.users.users ? fastrpc)
        && !(lib.hasInfix "fastrpc" sensorsDisabledConfig.config.services.udev.extraRules)
      )
      "profile 的最小默认值无法被用户配置覆盖"
      ''
        overridden deviceTree name: ${overrideConfig.config.hardware.deviceTree.name}
        overridden pipewire package: ${overrideConfig.config.services.pipewire.package.name}
        overridden libcamera configuration: verified
        overridden iio-sensor-proxy package: ${overrideConfig.config.hardware.sensor.iio.package.name}
        sensors disabled: no hexagonrpcd service, fastrpc user or udev rule
      '';

  moduleEl2Check =
    mkCheck "module-gaokun3-el2"
      (
        el2Config.config.hardware.deviceTree.enable
        && el2Config.config.hardware.deviceTree.name == "qcom/sc8280xp-huawei-gaokun3-el2.dtb"
        && kernelMatches el2Config
        &&
          el2Config.config.boot.kernelPackages.kernel.passthru.unwrappedKernel.drvPath
          == baseConfig.config.boot.kernelPackages.kernel.drvPath
        && el2Config.config.system.build ? gaokun3El2Efi
        &&
          el2Config.config.boot.loader.systemd-boot.enable
          == baseConfig.config.boot.loader.systemd-boot.enable
        && el2Config.config.boot.loader.systemd-boot.extraFiles == { }
        && el2Config.config.boot.loader.grub.enable == baseConfig.config.boot.loader.grub.enable
        && el2OverrideConfig.config.hardware.deviceTree.name == "qcom/custom-el2.dtb"
        &&
          el2OverrideConfig.config.boot.kernelPackages.kernel.drvPath
          == baseConfig.config.boot.kernelPackages.kernel.drvPath
        && el2SpecialisationConfig.config.hardware.deviceTree.name == "qcom/sc8280xp-huawei-gaokun3.dtb"
        &&
          el2SpecialisationConfig.config.specialisation.el2.configuration.hardware.deviceTree.name
          == "qcom/sc8280xp-huawei-gaokun3-el2.dtb"
        &&
          el2SpecialisationConfig.config.specialisation.el2.configuration.boot.kernelPackages.kernel.passthru.unwrappedKernel.drvPath
          == baseConfig.config.boot.kernelPackages.kernel.drvPath
        &&
          el2SpecialisationConfig.config.specialisation.el2.configuration.services.fprintd.package.drvPath
          == overlayPkgs.fprintd.drvPath
        && builtins.isString (toString el2SpecialisationConfig.config.system.build.toplevel.drvPath)
      )
      "EL2 profile 的默认配置不符合预期"
      ''
        deviceTree: qcom/sc8280xp-huawei-gaokun3-el2.dtb
        kernel package: ${el2Config.config.boot.kernelPackages.kernel.name}
        unwrapped kernel: ${projectKernel.name}
        standalone EFI build output: present
        boot.loader.* untouched: verified
        overrides: verified
      '';

  moduleInstallerCheck =
    mkCheck "module-installer"
      (
        installerSystem.hardware.deviceTree.enable
        && installerSystem.hardware.deviceTree.name == "qcom/sc8280xp-huawei-gaokun3.dtb"
        && kernelMatches installerConfig
        && lib.all (param: builtins.elem param installerSystem.boot.kernelParams) commonKernelParams
        && installerSystem.image.baseName == "nixos-gaokun3"
        && installerSystem.boot.initrd.allowMissingModules
        && !installerSystem.boot.supportedFilesystems.zfs
        && !installerSystem.boot.supportedFilesystems.cifs
        &&
          installerSystem.isoImage.volumeID == "nixos-gaokun3-${installerSystem.system.nixos.release}-aarch64"
        && installerSystem.isoImage.makeEfiBootable
        && !installerSystem.hardware.sensor.iio.enable
        && !(installerSystem.systemd.services ? hexagonrpcd)
        && installerSystem.isoImage.makeUsbBootable
        && !installerSystem.isoImage.makeBiosBootable
        && !installerSystem.isoImage.compressImage
        && !(lib.any (
          package: builtins.elem (lib.getName package) installerExcludedPackages
        ) installerSystem.environment.systemPackages)
        && installerPkg.name == "nixos-gaokun3.iso"
      )
      "安装镜像的默认配置不符合预期"
      ''
        kernel package: ${installerSystem.boot.kernelPackages.kernel.name}
        deviceTree: qcom/sc8280xp-huawei-gaokun3.dtb
        bootloader: systemd-boot with an explicit devicetree entry
        image: nixos-gaokun3.iso
        EL2 and touchscreen tuner packages: absent
      '';

  installerWiringCheck =
    pkgs.runCommand "gaokun3-installer-wiring"
      {
        nativeBuildInputs = [ pkgs.mtools ];
      }
      ''
        mcopy -i ${installerSystem.system.build.gaokun3InstallerEsp} \
          ::/loader/entries/nixos.conf nixos.conf

        grep -qF -- 'linux /EFI/nixos/${installerKernelDir}/${installerSystem.system.boot.loader.kernelFile}' nixos.conf
        grep -qF -- 'initrd /EFI/nixos/${installerInitrdDir}/${installerSystem.system.boot.loader.initrdFile}' nixos.conf
        grep -qF -- 'devicetree /EFI/nixos/${installerDeviceTreeDir}/${installerSystem.hardware.deviceTree.name}' nixos.conf
        grep -qF -- 'init=${installerToplevel}/init' nixos.conf
        touch "$out"
      '';

  initrdModulesCheck =
    let
      rootModules = lib.unique (
        baseConfig.config.boot.initrd.availableKernelModules ++ baseConfig.config.boot.initrd.kernelModules
      );
    in
    pkgs.runCommand "gaokun3-initrd-modules"
      {
        nativeBuildInputs = [ pkgs.kmod ];
      }
      ''
        set -euo pipefail

        for module in ${lib.concatMapStringsSep " " lib.escapeShellArg rootModules}; do
          modprobe --config no-config \
            -d ${lib.escapeShellArg (toString (lib.getOutput "modules" projectKernel))} \
            --set-version ${lib.escapeShellArg projectKernel.modDirVersion} \
            --show-depends "$module" >/dev/null
        done

        touch "$out"
      '';

  touchscreenTunerCheck =
    pkgs.runCommand "gaokun3-touchscreen-tuner"
      {
        nativeBuildInputs = [ pkgs.desktop-file-utils ];
      }
      ''
        test -x ${touchscreenTuner}/bin/touchscreen-tune
        test -x ${touchscreenTuner}/bin/gaokun-touchscreen-helper
        test -f ${touchscreenTuner}/share/icons/hicolor/scalable/apps/touchscreen-tune.svg
        test -L ${touchscreenTuner}/share/icons/hicolor/scalable/apps/org.gaokun3.TouchscreenTune.svg
        test -f ${touchscreenTuner}/share/pixmaps/touchscreen-tune.svg
        for size in 48 64 128 256; do
          test -s "${touchscreenTuner}/share/icons/hicolor/''${size}x''${size}/apps/touchscreen-tune.png"
          test -L "${touchscreenTuner}/share/icons/hicolor/''${size}x''${size}/apps/org.gaokun3.TouchscreenTune.png"
        done

        grep -qF -- 'Exec=${touchscreenTuner}/bin/touchscreen-tune' \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop
        grep -qF -- 'Icon=touchscreen-tune' \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop
        grep -qF -- 'StartupWMClass=org.gaokun3.TouchscreenTune' \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop
        desktop-file-validate \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop

        touch "$out"
      '';

  libfprintCheck =
    pkgs.runCommand "gaokun3-libfprint"
      {
        nativeBuildInputs = [ pkgs.binutils ];
      }
      ''
        set -euo pipefail

        libfprint_so="$(readlink -f ${libfprintPkg}/lib/libfprint-2.so)"
        test -f "$libfprint_so"
        strings "$libfprint_so" | grep -qF -- 'gaokun3_fpcmd'

        fprintd_bin="${overlayPkgs.fprintd}/libexec/fprintd"
        test -x "$fprintd_bin"
        readelf -d "$fprintd_bin" | grep -qF -- 'libfprint-2.so'
        readelf -d "$fprintd_bin" | grep -qF -- '${libfprintPkg}/lib'

        touch "$out"
      '';

  libcameraCheck =
    pkgs.runCommand "gaokun3-libcamera"
      {
        nativeBuildInputs = [ pkgs.binutils ];
      }
      ''
        set -euo pipefail

        test -x ${libcameraPkg}/bin/cam
        test -f ${libcameraPkg}/lib/gstreamer-1.0/libgstlibcamera.so
        test -f ${libcameraPkg}/lib/libcamera/ipa/ipa_qcom_ife.so
        test -s ${libcameraPkg}/lib/libcamera/ipa/ipa_qcom_ife.so.sign

        for tuning in hi846 ov13b10 s5k3l6 s5k4h7 uncalibrated; do
          test -f "${libcameraPkg}/share/libcamera/ipa/qcom-ife/$tuning.yaml"
        done

        libcamera_so="$(readlink -f ${libcameraPkg}/lib/libcamera.so)"
        test -f "$libcamera_so"
        strings "$libcamera_so" | grep -qxF -- '/etc/libcamera'

        spa_libcamera="${pipewirePkg}/lib/spa-0.2/libcamera/libspa-libcamera.so"
        test -f "$spa_libcamera"
        readelf -d "$spa_libcamera" | grep -qF -- 'libcamera.so'
        readelf -d "$spa_libcamera" | grep -qF -- '${libcameraPkg}/lib'

        wireplumber_bin="${wireplumberPkg}/bin/wireplumber"
        test -x "$wireplumber_bin"
        readelf -d "$wireplumber_bin" | grep -qF -- '${pipewirePkg}/lib'

        touch "$out"
      '';

  sensorsStackCheck =
    pkgs.runCommand "gaokun3-sensors-stack"
      {
        nativeBuildInputs = [
          pkgs.binutils
          pkgs.coreutils
        ];
      }
      ''
        set -euo pipefail

        # iio-sensor-proxy必须链接打过补丁的libssc-gaokun3，而不是上游libssc。
        proxy="${iioSensorProxyPkg}/libexec/iio-sensor-proxy"
        test -x "$proxy"
        readelf -d "$proxy" | grep -qF -- 'libssc.so.2'
        readelf -d "$proxy" | grep -qF -- '${libsscPkg}/lib'
        ! readelf -d "$proxy" | grep -qF -- '${nixpkgs.legacyPackages.aarch64-linux.libssc}/lib'
        test -x ${iioSensorProxyPkg}/bin/monitor-sensor

        # 补丁引入的SLPI重试日志字符串应出现在libssc-gaokun3中。
        strings "$(readlink -f ${libsscPkg}/lib/libssc.so)" | grep -qF -- 'not yet registered'

        # 附加udev规则为SDSP的fastrpc节点启用SSC加速度计，且上游规则仍在。
        rules=${iioSensorProxyPkg}/lib/udev/rules.d
        grep -qF -- 'KERNEL=="fastrpc-sdsp*", ENV{IIO_SENSOR_PROXY_TYPE}+="ssc-accel"' \
          "$rules/99-gaokun3-sensors.rules"
        grep -qF -- 'ssc-light' "$rules/80-iio-sensor-proxy.rules"

        test -x ${hexagonrpcPkg}/bin/hexagonrpcd

        # hexagonrpcd服务的数据根目录：文件集合与内容均需匹配，注册表标记文件为空。
        root=${firmwarePkg}/share/gaokun3/hexagonrpcd-root
        (cd "$root" && sha256sum --strict -c ${../pkgs/linux-firmware-gaokun3/hexagonrpcd-root.sha256} > /dev/null)
        test ! -s "$root/sensors/registry/registry"
        test "$(find "$root/sensors/config" -name '*.json' | wc -l)" = 26

        touch "$out"
      '';

  gaokun3El2HostTestsCheck =
    pkgs.runCommand "gaokun3-el2-host-tests"
      {
        nativeBuildInputs = [
          pkgs.stdenv.cc
          pkgs.python3
        ];
      }
      ''
        set -euo pipefail

        # 宿主 C 单元测试：校验 PE32+、内存图快照、carveout 保留区和 PE 节区解析。
        cc -std=c11 -O2 -Wall -Wextra -Werror -fsanitize=address,undefined \
          -I${../pkgs/gaokun3-el2}/src \
          ${../pkgs/gaokun3-el2}/tests/host_test.c \
          -o "$TMPDIR/host_test"
        "$TMPDIR/host_test"

        # 组装工具结构校验单测（离线合成数据）。
        python3 ${../pkgs/gaokun3-el2}/tests/test_wrap.py

        touch "$out"
      '';

  gaokun3El2Check =
    let
      el2Pkg = packagesForAarch64.gaokun3-el2;
      tcbPkg = packagesForAarch64.tcblaunch-gaokun3;
      el2DtbPkg = el2BuildConfig.config.hardware.deviceTree.package;
      el2KernelPkg = el2BuildConfig.config.boot.kernelPackages.kernel;
      el2Standalone = el2BuildConfig.config.system.build.gaokun3El2Efi;
    in
    pkgs.runCommand "gaokun3-el2-build-check"
      {
        nativeBuildInputs = [
          pkgs.dtc
          pkgs.python3
        ];
      }
      ''
        set -euo pipefail

        # 1. 验证纯开源 stub 与组装产物均为合法 ARM64 PE32+ EFI_APPLICATION 且含预期节区。
        python3 - \
          ${lib.escapeShellArg "${el2Pkg}/share/gaokun3/gaokun3-el2-stub.efi"} \
          ${lib.escapeShellArg "${el2KernelPkg}/Image"} \
          ${lib.escapeShellArg "${el2Standalone}"} \
          ${lib.escapeShellArg "${tcbPkg}/share/gaokun3/tcblaunch.exe"} <<'PY'
        import importlib.util
        import sys
        from pathlib import Path

        wrap_path = Path("${../pkgs/gaokun3-el2/tools/wrap-el2-efi.py}")
        spec = importlib.util.spec_from_file_location("wrap_el2_efi", wrap_path)
        wrap = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(wrap)

        stub_p, wrapped_p, standalone_p, tcb_p = map(Path, sys.argv[1:5])

        wrap.check_tcblaunch(tcb_p.read_bytes())

        stub_info = wrap.parse_pe32plus(stub_p.read_bytes())
        assert stub_info["subsystem"] == 10
        assert stub_info["reloc_rva"] and stub_info["reloc_size"]
        stub_secs = {s["name"]: s for s in stub_info["sections"]}
        assert ".text" in stub_secs and (stub_secs[".text"]["vaddr"] & 0xFFF) == 0
        assert stub_secs[".text"]["vsize"] >= 0x2000

        wrapped_info = wrap.parse_pe32plus(wrapped_p.read_bytes())
        assert wrapped_info["subsystem"] == 10
        assert wrapped_info["reloc_rva"] and wrapped_info["reloc_size"]
        wrapped_secs = {s["name"] for s in wrapped_info["sections"]}
        for req in (".linux", ".tcb", ".qadsp", ".qcdsp", ".qslpi"):
            assert req in wrapped_secs, f"wrapped kernel Image missing {req}"

        standalone_info = wrap.parse_pe32plus(standalone_p.read_bytes())
        assert standalone_info["subsystem"] == 10
        assert standalone_info["reloc_rva"] and standalone_info["reloc_size"]
        standalone_secs = {s["name"] for s in standalone_info["sections"]}
        for req in (".linux", ".initrd", ".dtb", ".cmdline", ".tcb", ".qadsp", ".qcdsp", ".qslpi"):
            assert req in standalone_secs, f"standalone EL2 EFI missing {req}"
        PY

        # 2. 验证 EL2 DTB 存在且同时包含 EL2 修改与 WCN6855 board variant overlay。
        dtb="${el2DtbPkg}/qcom/sc8280xp-huawei-gaokun3-el2.dtb"
        test -s "$dtb"
        dtc -I dtb -O dts -o "$TMPDIR/el2.dts" "$dtb"
        grep -qF -- 'qcom,broken-reset;' "$TMPDIR/el2.dts"
        grep -qF -- 'qcom,calibration-variant = "NTM_TW220";' "$TMPDIR/el2.dts"
        grep -qF -- 'qcom,shm-bridge-vmid' "$TMPDIR/el2.dts"

        touch "$out"
      '';

  documentationLinksCheck =
    pkgs.runCommand "documentation-links-check"
      {
        SSL_CERT_FILE = "${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt";
        nativeBuildInputs = [ pkgs.lychee ];
      }
      ''
        set -euo pipefail

        lychee --offline --include-fragments --no-progress ${lib.escapeShellArg (toString self.outPath)}

        touch $out
      '';

  packageBuilds =
    let
      packageSet = removeAttrs packagesForAarch64 [ "default" ];
      packageNames = builtins.attrNames packageSet;
    in
    pkgs.runCommand "gaokun3-package-builds" { } ''
      mkdir -p $out
      ${lib.concatMapStringsSep "\n" (
        name: "ln -s ${lib.escapeShellArg (toString packageSet.${name})} $out/${name}"
      ) packageNames}
    '';
in
{
  eval = evalCheck;
  overlay = overlayCheck;
  module-gaokun3 = moduleBaseCheck;
  module-fprintd = moduleFprintdCheck;
  module-overrides = moduleOverrideCheck;
  module-gaokun3-el2 = moduleEl2Check;
  module-installer = moduleInstallerCheck;
  gaokun3-el2-host-tests = gaokun3El2HostTestsCheck;
  documentation-links = documentationLinksCheck;
}
// lib.optionalAttrs isAarch64 {
  gaokun3-el2 = gaokun3El2Check;
  initrd-modules = initrdModulesCheck;
  installer-wiring = installerWiringCheck;
  libcamera-gaokun3 = libcameraCheck;
  libfprint-gaokun3 = libfprintCheck;
  package-builds = packageBuilds;
  sensors-stack = sensorsStackCheck;
  touchscreen-tuner = touchscreenTunerCheck;
}
