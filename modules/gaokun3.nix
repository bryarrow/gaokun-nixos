{ lib, pkgs, ... }:
{
  boot.kernelPackages =
    lib.mkDefault pkgs.linuxPackages_gaokun3;

  hardware.deviceTree.enable = true;
  hardware.deviceTree.name =
    lib.mkDefault "qcom/sc8280xp-huawei-gaokun3.dtb";
}
