{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "touchscreen-tuner";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for touchscreen-tuner." > $out/share/gaokun3/touchscreen-tuner-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the touchscreen tuning tool";
    platforms = lib.platforms.aarch64;
  };
}
