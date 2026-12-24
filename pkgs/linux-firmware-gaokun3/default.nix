{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "linux-firmware-gaokun3";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for linux-firmware-gaokun3." > $out/share/gaokun3/linux-firmware-gaokun3-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the gaokun3 model firmware bundle";
    license = lib.licenses.unfreeRedistributable;
    platforms = lib.platforms.aarch64;
  };
}
