{
  alsa-ucm-conf,
  lib,
  stdenvNoCC,
}:
let
  pname = "alsa-ucm-conf-gaokun3";
  version = "${alsa-ucm-conf.version}-gaokun3";
in
stdenvNoCC.mkDerivation {
  inherit pname version;

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out"
    cp -a ${alsa-ucm-conf}/share/alsa/ucm2/. "$out/"
    # 源码树来自只读 store，覆盖入口文件前先恢复用户写权限。
    chmod -R u+w "$out"
    rm "$out/Qualcomm/sc8280xp/sc8280xp.conf"
    install -Dm0444 ${./sc8280xp.conf} \
      "$out/Qualcomm/sc8280xp/sc8280xp.conf"

    install -Dm0444 ${./LICENSE.gpl2} \
      "$out/share/licenses/${pname}/LICENSE.gpl2"

    runHook postInstall
  '';

  doInstallCheck = true;

  installCheckPhase = ''
    runHook preInstallCheck

    test -s "$out/ucm.conf"
    test -s "$out/Qualcomm/sc8280xp/LENOVO-X13s.conf"
    cmp ${./sc8280xp.conf} \
      "$out/Qualcomm/sc8280xp/sc8280xp.conf"
    test -s "$out/share/licenses/${pname}/LICENSE.gpl2"

    runHook postInstallCheck
  '';

  meta = {
    description = "ALSA UCM2 configuration for the Huawei MateBook E Go 2023 (gaokun3)";
    homepage = "https://github.com/whitelewi1-ctrl/matebook-e-go-linux";
    license = [
      lib.licenses.bsd3
      lib.licenses.gpl2Only
    ];
    platforms = lib.platforms.linux;
  };
}
