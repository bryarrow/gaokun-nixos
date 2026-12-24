{ self }:
final: prev:
let
  system = prev.stdenv.hostPlatform.system;
in
prev.lib.optionalAttrs (system == "aarch64-linux") {
  linuxPackages_gaokun3 = prev.linuxPackagesFor self.packages.${system}.linux-gaokun3;

  linux-firmware-gaokun3 = self.packages.${system}.linux-firmware-gaokun3;

  audioreach-topology-gaokun3 = self.packages.${system}.audioreach-topology-gaokun3;

  alsa-ucm-conf-gaokun3 = self.packages.${system}.alsa-ucm-conf-gaokun3;

  patch-nvm-bdaddr = self.packages.${system}.patch-nvm-bdaddr;

  touchscreen-tuner = self.packages.${system}.touchscreen-tuner;

  qebspil = self.packages.${system}.qebspil;
  slbounce = self.packages.${system}.slbounce;
  gaokun3-el2 = self.packages.${system}.gaokun3-el2;
}
