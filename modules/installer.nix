{
  config,
  lib,
  nixpkgsSource,
  pkgs,
  ...
}:
let
  deviceTree = config.hardware.deviceTree;
  kernel = config.boot.kernelPackages.kernel;
  kernelFile = config.system.boot.loader.kernelFile;
  initrd = config.system.build.initialRamdisk;
  initrdFile = config.system.boot.loader.initrdFile;

  kernelDir = baseNameOf (toString kernel);
  initrdDir = baseNameOf (toString initrd);
  deviceTreeDir = baseNameOf (toString deviceTree.package);

  systemdBootEfi = "${config.systemd.package}/lib/systemd/boot/efi/systemd-boot${pkgs.stdenv.hostPlatform.efiArch}.efi";
  removableBootName = "BOOT${lib.toUpper pkgs.stdenv.hostPlatform.efiArch}.EFI";

  # init= 只需要指向 ISO squashfs 中存在的 toplevel，不应让 ESP 的构建输入
  # 依赖整个 live 系统闭包。
  toplevel = builtins.unsafeDiscardStringContext (toString config.system.build.toplevel);

  esp =
    pkgs.runCommand "gaokun3-installer-esp"
      {
        nativeBuildInputs = with pkgs; [
          coreutils
          dosfstools
          findutils
          libfaketime
          mtools
        ];
        strictDeps = true;
      }
      ''
        set -euo pipefail

        staging="$(mktemp -d)"
        trap 'rm -rf -- "$staging"' EXIT
        cd "$staging"

        mkdir -p EFI/BOOT EFI/systemd
        mkdir -p "EFI/nixos/${kernelDir}" "EFI/nixos/${initrdDir}"
        mkdir -p "EFI/nixos/${deviceTreeDir}/${dirOf deviceTree.name}"
        mkdir -p loader/entries

        cp ${lib.escapeShellArg "${kernel}/${kernelFile}"} \
          "EFI/nixos/${kernelDir}/${kernelFile}"
        cp ${lib.escapeShellArg "${initrd}/${initrdFile}"} \
          "EFI/nixos/${initrdDir}/${initrdFile}"
        cp ${lib.escapeShellArg "${deviceTree.package}/${deviceTree.name}"} \
          "EFI/nixos/${deviceTreeDir}/${deviceTree.name}"

        cp ${lib.escapeShellArg systemdBootEfi} "EFI/BOOT/${removableBootName}"
        cp ${lib.escapeShellArg systemdBootEfi} \
          "EFI/systemd/systemd-boot${pkgs.stdenv.hostPlatform.efiArch}.efi"

        cat > loader/loader.conf <<'EOF'
        default nixos.conf
        timeout 10
        editor yes
        EOF

        cat > loader/entries/nixos.conf <<EOF
        title NixOS gaokun3 installer
        version ${config.system.nixos.label}
        linux /EFI/nixos/${kernelDir}/${kernelFile}
        initrd /EFI/nixos/${initrdDir}/${initrdFile}
        devicetree /EFI/nixos/${deviceTreeDir}/${deviceTree.name}
        options init=${toplevel}/init ${lib.concatStringsSep " " config.boot.kernelParams}
        EOF

        find . -exec touch --date=2000-01-01 {} +

        usage_size=$(( $(du --block-size=1M --apparent-size -s . | cut -f1) * 1024 * 1024 ))
        image_size=$(( (usage_size * 110 / 100 + 1048575) / 1048576 * 1048576 ))
        truncate --size="$image_size" "$out"
        mkfs.vfat --invariant -i 12345678 -n NIXOSINST "$out"

        for dir in $(find . -mindepth 1 -type d -printf '%P\n' | sort); do
          faketime "2000-01-01 00:00:00" mmd -i "$out" "::$dir"
        done
        for file in $(find . -type f -printf '%P\n' | sort); do
          mcopy -pvm -i "$out" "$file" "::$file"
        done

        fsck.vfat -vn "$out"
      '';

  # 官方安装镜像的 ISO 根目录不需要 GRUB 的 EFI 树；把 EFI 启动镜像替换为
  # 含内核、initrd 和 DTB 的 systemd-boot ESP。
  contents =
    lib.filter (
      entry: entry.target != "/boot/efi.img" && !(lib.hasPrefix "/EFI" entry.target)
    ) config.isoImage.contents
    ++ [
      {
        source = esp;
        target = "/boot/efi.img";
      }
    ];
in
{
  imports = [ ./gaokun3.nix ];

  boot.kernelParams = [
    "clk_ignore_unused"
    "pd_ignore_unused"
    "arm64.nopauth"
    "iommu.passthrough=0"
    "iommu.strict=0"
    "deferred_probe_timeout=10"
    "fw_devlink.sync_state=timeout"
    "efi=noruntime"
    "fbcon=rotate:1"
    "usbhid.quirks=0x12d1:0x10b8:0x21000000"
    "plymouth.enable=0"
  ];

  # gaokun3 的 USB、存储和输入设备必须在 initrd 中可用，才能从安装介质
  # 找到 ISO9660 根并进入 live 系统。
  boot.initrd.availableKernelModules = [
    "nvme"
    "phy-qcom-qmp-pcie"
    "phy-qcom-qmp-combo"
    "phy-qcom-qmp-usb"
    "phy-qcom-snps-femto-v2"
    "usb-storage"
    "uas"
    "typec"
    "pci-pwrctrl-pwrseq"
    "ath11k"
    "ath11k_pci"
    "i2c-hid-of"
    "lpasscc_sc8280xp"
    "snd-soc-sc8280xp"
    "pinctrl_sc8280xp_lpass_lpi"
  ];

  # 官方最小安装器面向通用硬件，而本机精简内核不提供其中部分模块。
  boot.initrd.allowMissingModules = true;

  # 这些文件系统不是安装流程所需，固定内核也不提供对应模块。
  boot.supportedFilesystems.zfs = lib.mkForce false;
  boot.supportedFilesystems.cifs = lib.mkForce false;

  image.baseName = lib.mkForce "nixos-gaokun3";
  isoImage.edition = lib.mkForce "gaokun3";

  # 供检查读取，确认 loader entry 确实同时指定 kernel、initrd 和 DTB。
  system.build.gaokun3InstallerEsp = esp;

  system.build.isoImage = lib.mkForce (
    pkgs.callPackage "${nixpkgsSource}/nixos/lib/make-iso9660-image.nix" (
      {
        inherit (config.isoImage)
          compressImage
          squashfsCompression
          volumeID
          ;
        isoName = "${config.image.baseName}.iso";
        bootable = config.isoImage.makeBiosBootable;
        bootImage = "/isolinux/isolinux.bin";
        syslinux = if config.isoImage.makeBiosBootable then pkgs.syslinux else null;
        squashfsContents = config.isoImage.storeContents;
        inherit contents;
      }
      // lib.optionalAttrs (config.isoImage.makeUsbBootable && config.isoImage.makeBiosBootable) {
        usbBootable = true;
        isohybridMbrImage = "${pkgs.syslinux}/share/syslinux/isohdpfx.bin";
      }
      // lib.optionalAttrs config.isoImage.makeEfiBootable {
        efiBootable = true;
        efiBootImage = "boot/efi.img";
      }
    )
  );
}
