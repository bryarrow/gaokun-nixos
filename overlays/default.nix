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

  libfprint-gaokun3 = prev.callPackage ../pkgs/libfprint-gaokun3 {
    inherit (prev) libfprint;
  };
  # nixpkgs中仅fprintd直接依赖libfprint，覆写后可使标准services.fprintd与GDM
  # 直接使用gaokun3_fpcmd驱动，同时不波及桌面软件包缓存。
  libfprint = final.libfprint-gaokun3;

  libcamera-gaokun3 = prev.callPackage ../pkgs/libcamera-gaokun3 { };
  pipewire-gaokun3 = prev.callPackage ../pkgs/pipewire-gaokun3 {
    inherit (final) libcamera-gaokun3;
  };
  wireplumber-gaokun3 = prev.callPackage ../pkgs/wireplumber-gaokun3 {
    inherit (final) pipewire-gaokun3;
  };

  qebspil = self.packages.${system}.qebspil;
  slbounce = self.packages.${system}.slbounce;
  gaokun3-el2 = self.packages.${system}.gaokun3-el2;
}
