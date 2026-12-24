{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "qebspil";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for qebspil." > $out/share/gaokun3/qebspil-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the qebspil UEFI driver";
    platforms = lib.platforms.aarch64;
  };
}
