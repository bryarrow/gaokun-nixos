{
  lib,
  stdenv,
  fetchFromGitHub,
  qebspilAlwaysStart ? false,
}:
let
  sources = import ./sources.nix { inherit fetchFromGitHub; };
in
stdenv.mkDerivation {
  pname = "qebspil";
  version = "0-unstable-2025-10-25";

  src = sources.qebspil;

  strictDeps = true;

  # EFI 固件运行时不提供 glibc，必须由构建代码自行处理栈保护。
  hardeningDisable = [ "stackprotector" ];

  postPatch = ''
    mkdir -p external

    rm -rf external/gnu-efi
    cp -r ${sources.gnuEfi} external/gnu-efi
    chmod -R u+w external/gnu-efi

    rm -rf external/dtc
    cp -r ${sources.dtc} external/dtc
    chmod -R u+w external/dtc
  '';

  makeFlags = [
    "ARCH=aarch64"
    "CROSS_COMPILE=${stdenv.cc.targetPrefix}"
    "QEBSPIL_ALWAYS_START=${if qebspilAlwaysStart then "1" else "0"}"
  ];

  # .efi 是已经链接完成的 EFI 映像，不能再由 binutils strip。
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm0644 out/qebspilaa64.efi \
      $out/share/gaokun3/qebspilaa64.efi

    runHook postInstall
  '';

  meta = {
    description = "Qualcomm Exit Boot Services Peripheral Image Loader UEFI driver";
    homepage = "https://github.com/stephan-gh/qebspil";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.aarch64;
  };
}
