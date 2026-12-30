{
  config,
  lib,
  pkgs,
  ...
}:
let
  firmwareRoot = "${pkgs.linux-firmware-gaokun3}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3";
  tcblaunchPath = "${pkgs.tcblaunch-gaokun3}/share/gaokun3/tcblaunch.exe";
  baseKernelPackages = pkgs.linuxPackages_gaokun3;

  # 仅对既有 linux-gaokun3 的 Image 套上独立 EL2 EFI 应用外壳，不重新编译内核，
  # modules/dtbs/dev/version/modDirVersion 全部原样透传。
  wrappedKernel = pkgs.gaokun3-el2.wrapKernel {
    kernel = baseKernelPackages.kernel;
    tcblaunch = tcblaunchPath;
    adspFirmware = "${firmwareRoot}/qcadsp8280.mbn";
    cdspFirmware = "${firmwareRoot}/qccdsp8280.mbn";
    slpiFirmware = "${firmwareRoot}/qcslpi8280.mbn";
  };

  # init= 仅传递系统入口路径，避免独立 EFI 应用构建产生对整个系统闭包的循环依赖。
  toplevel = builtins.unsafeDiscardStringContext (toString config.system.build.toplevel);

  unwrappedKernel =
    config.boot.kernelPackages.kernel.passthru.unwrappedKernel or config.boot.kernelPackages.kernel;

  standaloneEfi = pkgs.gaokun3-el2.buildStandaloneEfi {
    kernel = "${unwrappedKernel}/${config.system.boot.loader.kernelFile}";
    initrd = "${config.system.build.initialRamdisk}/${config.system.boot.loader.initrdFile}";
    devicetree = "${config.hardware.deviceTree.package}/${config.hardware.deviceTree.name}";
    cmdline = "init=${toplevel}/init ${lib.concatStringsSep " " config.boot.kernelParams}";
    tcblaunch = tcblaunchPath;
    adspFirmware = "${firmwareRoot}/qcadsp8280.mbn";
    cdspFirmware = "${firmwareRoot}/qccdsp8280.mbn";
    slpiFirmware = "${firmwareRoot}/qcslpi8280.mbn";
  };
in
{
  # 优先于基础 profile 的 mkDefault (1000)，同时保留用户普通赋值 (100) 覆盖能力。
  hardware.deviceTree.name = lib.mkOverride 900 "qcom/sc8280xp-huawei-gaokun3-el2.dtb";

  # 共用 linux-gaokun3 内核与模块集合，仅替换启动入口 Image 为独立 EL2 EFI 应用，
  # 使 systemd-boot 等 EFI-stub 启动器无需任何 extraFiles 或启动器选项即可启动 EL2。
  boot.kernelPackages = lib.mkOverride 900 (
    baseKernelPackages.extend (
      _final: _prev: {
        kernel = wrappedKernel;
      }
    )
  );

  # 为 GRUB chainloader、Limine efi_chainload、rEFInd 或 UEFI 固件直启提供
  # 完整自包含的单文件 EL2 EFI 应用，不触碰任何 boot.loader.* 选项。
  system.build.gaokun3El2Efi = standaloneEfi;
}
