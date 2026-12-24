{
  lib,
  stdenv,
  fetchFromGitHub,
  glibc,
  slbounceAlwaysSwitch ? false,
}:
let
  sources = import ./sources.nix { inherit fetchFromGitHub; };
in
stdenv.mkDerivation {
  pname = "slbounce";
  version = "0-unstable-2025-10-26";

  src = sources.slbounce;

  strictDeps = true;

  # EFI 固件运行时不提供 glibc，必须由构建代码自行处理栈保护。
  hardeningDisable = [ "stackprotector" ];

  postPatch = ''
    mkdir -p external

    rm -rf external/arm64-sysreg-lib
    cp -r ${sources.arm64Sysreg} external/arm64-sysreg-lib
    chmod -R u+w external/arm64-sysreg-lib

    rm -rf external/gnu-efi
    cp -r ${sources.gnuEfi} external/gnu-efi
    chmod -R u+w external/gnu-efi

    rm -rf external/dtc
    cp -r ${sources.dtc} external/dtc
    chmod -R u+w external/dtc

    # 上游 Makefile 将 /usr/include/elf.h 符号链接进 gnu-efi；构建沙箱中不存在
    # 该路径，因此提供目标架构 glibc 的同一头文件。
    cp ${lib.getDev glibc}/include/elf.h external/gnu-efi/inc/elf.h
  '';

  makeFlags = [
    "ARCH=aarch64"
    "CROSS_COMPILE=${stdenv.cc.targetPrefix}"
  ]
  ++ lib.optional slbounceAlwaysSwitch "SLBOUNCE_ALWAYS_SWITCH=1";

  # .efi 是已经链接完成的 EFI 映像，不能再由 binutils strip。
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm0644 out/slbounce.efi \
      $out/share/gaokun3/slbounceaa64.efi

    runHook postInstall
  '';

  meta = {
    description = "Alternative implementation of Qualcomm Secure Launch for Qualcomm ARM devices";
    homepage = "https://github.com/TravMurav/slbounce";
    license = lib.licenses.bsd3;
    platforms = lib.platforms.aarch64;
  };
}
