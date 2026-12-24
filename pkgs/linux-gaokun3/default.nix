{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "linux-gaokun3";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for linux-gaokun3." > $out/share/gaokun3/linux-gaokun3-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the gaokun3 kernel package";
    platforms = lib.platforms.aarch64;
  };
}
