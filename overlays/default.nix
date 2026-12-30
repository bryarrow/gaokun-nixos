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

  libfprint-gaokun3 =
    if prev ? libfprint-gaokun3 then
      prev.libfprint-gaokun3
    else
      prev.callPackage ../pkgs/libfprint-gaokun3 {
        inherit (prev) libfprint;
      };
  # nixpkgs中仅fprintd直接依赖libfprint，覆写后可使标准services.fprintd与GDM
  # 直接使用gaokun3_fpcmd驱动，同时不波及桌面软件包缓存。
  # 上面的 prev ? libfprint-gaokun3 守卫保证 overlay 重复叠加时仍保持幂等，
  # 避免 prev.libfprint 指向外层 final.libfprint-gaokun3 引发无限递归。
  libfprint = final.libfprint-gaokun3;

  libcamera-gaokun3 = prev.callPackage ../pkgs/libcamera-gaokun3 { };
  pipewire-gaokun3 = prev.callPackage ../pkgs/pipewire-gaokun3 {
    inherit (final) libcamera-gaokun3;
  };
  wireplumber-gaokun3 = prev.callPackage ../pkgs/wireplumber-gaokun3 {
    inherit (final) pipewire-gaokun3;
  };

  # SLPI传感器栈同样以独立包名暴露，不覆写上游hexagonrpc、libssc与
  # iio-sensor-proxy，避免波及其他软件包的二进制缓存。
  hexagonrpc-gaokun3 = prev.callPackage ../pkgs/hexagonrpc-gaokun3 { };
  libssc-gaokun3 = prev.callPackage ../pkgs/libssc-gaokun3 { };
  iio-sensor-proxy-gaokun3 = prev.callPackage ../pkgs/iio-sensor-proxy-gaokun3 {
    inherit (final) libssc-gaokun3;
  };

  tcblaunch-gaokun3 = self.packages.${system}.tcblaunch-gaokun3;
  gaokun3-el2 = self.packages.${system}.gaokun3-el2;
}
