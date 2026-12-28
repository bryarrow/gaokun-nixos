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
    "qebspil"
    "slbounce"
    "touchscreen-tuner"
  ];

  # 所有模块检查都在目标架构上评估；checks.x86_64-linux 只是为
  # 开发机提供同样的评估检查，不构建 aarch64 产物。
  # 这里不自动导入基础 profile，由各个 config 显式选择要验证的入口。
  nixosFor =
    modules:
    nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        {
          nixpkgs.config.allowUnfreePredicate =
            pkg: builtins.elem (lib.getName pkg) [ "linux-firmware-gaokun3" ];
        }
      ]
      ++ modules;
    };

  baseConfig = nixosFor [ self.nixosModules.gaokun3 ];
  el2Config = nixosFor [ self.nixosModules.gaokun3-el2 ];
  overrideConfig = nixosFor [
    self.nixosModules.gaokun3
    { hardware.deviceTree.name = "qcom/test-gaokun3.dtb"; }
  ];

  expectedPackageNames = [
    "linux-gaokun3"
    "linux-firmware-gaokun3"
    "audioreach-topology-gaokun3"
    "alsa-ucm-conf-gaokun3"
    "patch-nvm-bdaddr"
    "touchscreen-tuner"
    "qebspil"
    "slbounce"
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
    "qebspil"
    "slbounce"
    "gaokun3-el2"
  ];

  packagesForAarch64 = self.packages.aarch64-linux;
  overlayPkgs = nixpkgs.legacyPackages.aarch64-linux.extend self.overlays.default;

  projectKernel = packagesForAarch64.linux-gaokun3;
  touchscreenTuner = packagesForAarch64.touchscreen-tuner;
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
      )
      "aarch64-linux overlay 不符合预期"
      ''
        overlay packages: ${lib.concatStringsSep ", " expectedOverlayNames}
        kernel: ${overlayPkgs.linuxPackages_gaokun3.kernel.name}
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
        && baseConfig.config.systemd.services ? patch-nvm-bdaddr
        && baseConfig.config.systemd.services ? gaokun3-load-hci-uart
        && lib.any (lib.hasPrefix "L+ /lib/firmware ") baseConfig.config.systemd.tmpfiles.rules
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
        firmware fallback directory: required
        gaokun3 custom option: absent
      '';

  moduleOverrideCheck =
    mkCheck "module-overrides"
      (overrideConfig.config.hardware.deviceTree.name == "qcom/test-gaokun3.dtb")
      "profile 的最小默认值无法被用户配置覆盖"
      ''
        overridden deviceTree name: ${overrideConfig.config.hardware.deviceTree.name}
      '';

  moduleEl2Check =
    mkCheck "module-gaokun3-el2"
      (
        el2Config.config.hardware.deviceTree.enable
        && el2Config.config.hardware.deviceTree.name == "qcom/sc8280xp-huawei-gaokun3.dtb"
        && kernelMatches el2Config
      )
      "EL2 profile 的默认配置不符合预期"
      ''
        deviceTree: qcom/sc8280xp-huawei-gaokun3.dtb
        kernel package: ${el2Config.config.boot.kernelPackages.kernel.name}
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

        grep -qF -- 'Exec=${touchscreenTuner}/bin/touchscreen-tune' \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop
        grep -qF -- 'Icon=touchscreen-tune' \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop
        desktop-file-validate \
          ${touchscreenTuner}/share/applications/touchscreen-tune.desktop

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
  module-overrides = moduleOverrideCheck;
  module-gaokun3-el2 = moduleEl2Check;
  module-installer = moduleInstallerCheck;
  documentation-links = documentationLinksCheck;
}
// lib.optionalAttrs isAarch64 {
  initrd-modules = initrdModulesCheck;
  installer-wiring = installerWiringCheck;
  package-builds = packageBuilds;
  touchscreen-tuner = touchscreenTunerCheck;
}
