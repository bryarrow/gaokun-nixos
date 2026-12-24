{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "slbounce";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for slbounce." > $out/share/gaokun3/slbounce-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the slbounce UEFI application";
    platforms = lib.platforms.aarch64;
  };
}
