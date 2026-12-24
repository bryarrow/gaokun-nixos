{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "alsa-ucm-conf-gaokun3";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for alsa-ucm-conf-gaokun3." > $out/share/gaokun3/alsa-ucm-conf-gaokun3-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the gaokun3 ALSA UCM2 configuration";
    platforms = lib.platforms.aarch64;
  };
}
