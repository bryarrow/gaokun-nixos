{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "installer-iso";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for installer-iso." > $out/share/gaokun3/installer-iso-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the gaokun3 installation image";
    platforms = lib.platforms.aarch64;
  };
}
