{
  fetchurl,
  lib,
  stdenvNoCC,
}:
let
  version = "20261124";
  pname = "audioreach-topology-gaokun3";

  # 直接固定linux-firmware中的单个文件，避免把整个unfree固件包引入依赖图，
  # 同时继续使用上游维护的SC8280XP拓扑。
  topology = fetchurl {
    url = "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/${version}/qcom/sc8280xp/LENOVO/21BX/audioreach-tplg.bin";
    hash = "sha256-NzRHQArrGd9FWRzTrVL6WL+JjmuwWJLUbs8VyfGP2aY=";
  };

  licence = fetchurl {
    url = "https://gitlab.com/kernel-firmware/linux-firmware/-/raw/${version}/LICENSES/LICENCE.linaro";
    hash = "sha256-VoJMdniEODvHf94JbAhNFbnNFn5cfmhh6DovKTngz9A=";
  };

  firmwareRoot = "qcom/sc8280xp/HUAWEI/gaokun3";
  topologyAlias = "qcom/sc8280xp/SC8280XP-HUAWEI-GAOKUN3-tplg.bin";
in
stdenvNoCC.mkDerivation {
  inherit pname version;

  src = topology;

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm0444 "$src" \
      "$out/lib/firmware/${firmwareRoot}/audioreach-tplg.bin"
    mkdir -p "$out/lib/firmware/qcom/sc8280xp"
    ln -s HUAWEI/gaokun3/audioreach-tplg.bin \
      "$out/lib/firmware/${topologyAlias}"
    install -Dm0444 "${licence}" \
      "$out/share/licenses/${pname}/LICENCE.linaro"

    runHook postInstall
  '';

  doInstallCheck = true;

  installCheckPhase = ''
    runHook preInstallCheck

    cmp "$src" \
      "$out/lib/firmware/${firmwareRoot}/audioreach-tplg.bin"
    test -L "$out/lib/firmware/${topologyAlias}"
    test "$(readlink "$out/lib/firmware/${topologyAlias}")" = \
      "HUAWEI/gaokun3/audioreach-tplg.bin"
    test -s "$out/share/licenses/${pname}/LICENCE.linaro"

    runHook postInstallCheck
  '';

  meta = {
    description = "AudioReach topology for the Huawei MateBook E Go 2023 (gaokun3)";
    homepage = "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git";
    license = lib.licenses.bsd3;
    platforms = lib.platforms.linux;
    sourceProvenance = with lib.sourceTypes; [ binaryFirmware ];
  };
}
