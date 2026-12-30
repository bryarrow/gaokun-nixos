{
  fetchurl,
  lib,
  stdenvNoCC,
}:
let
  # Windows 11 22H2 ARM64 (10.0.22621.382) 旧版 tcblaunch.exe。
  # Qualcomm QHEE Secure Launch SMC (0xC3000001) 会校验该 PE 映像的微软
  # Authenticode 签名链，因此无法从源码构建，只能直接使用微软官方签名版本。
  # 通过 PE32+ 头中的 TimeDateStamp (0xB3789A1A) 与 SizeOfImage (0xec000)
  # 直接向 Microsoft Public Symbol Server 索引下载。
  version = "10.0.22621.382";
  expectedSize = "854832";
  expectedSha256 = "20679a1586d0211d1ff98730194bd53bbd10b7c844f3b6b3c6b404011b033b28";

  src = fetchurl {
    url = "https://msdl.microsoft.com/download/symbols/tcblaunch.exe/B3789A1Aec000/tcblaunch.exe";
    hash = "sha256-IGeaFYbQIR0f+YcwGUvVO70Qt8hE87azxrQEARsDOyg=";
  };
in
stdenvNoCC.mkDerivation {
  pname = "tcblaunch-gaokun3";
  inherit version src;

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm0444 "$src" "$out/share/gaokun3/tcblaunch.exe"

    runHook postInstall
  '';

  doInstallCheck = true;

  installCheckPhase = ''
    runHook preInstallCheck

    actual_size="$(wc -c < "$out/share/gaokun3/tcblaunch.exe" | tr -d '[:space:]')"
    test "$actual_size" = "${expectedSize}"
    echo "${expectedSha256}  $out/share/gaokun3/tcblaunch.exe" | sha256sum -c -

    runHook postInstallCheck
  '';

  meta = {
    description = "Microsoft-signed Windows 11 22H2 ARM64 tcblaunch.exe for Qualcomm Secure Launch EL2 boot";
    homepage = "https://msdl.microsoft.com/download/symbols/tcblaunch.exe/B3789A1Aec000/tcblaunch.exe";
    # 微软专有二进制，受 Microsoft Public Symbol Server 条款约束，禁止公开再分发。
    license = lib.licenses.unfree;
    platforms = lib.platforms.linux;
  };
}
