{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "gaokun3-el2";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for gaokun3-el2." > $out/share/gaokun3/gaokun3-el2-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the gaokun3 EL2 EFI application";
    platforms = lib.platforms.aarch64;
  };
}
