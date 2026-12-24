{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "patch-nvm-bdaddr";
  version = "0.0.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/share/gaokun3
    echo "Placeholder for patch-nvm-bdaddr." > $out/share/gaokun3/patch-nvm-bdaddr-placeholder.txt
    runHook postInstall
  '';

  meta = {
    description = "Placeholder for the Bluetooth NVM BDADDR patcher";
    platforms = lib.platforms.aarch64;
  };
}
