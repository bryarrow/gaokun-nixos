{
  fetchFromGitHub,
  lib,
  stdenvNoCC,
}:
let
  # 只取固定提交中的机型专用固件；通用 WCN6855、蓝牙和 GPU 固件由
  # nixpkgs 的 linux-firmware 提供。
  src = fetchFromGitHub {
    owner = "bryarrow";
    repo = "linux-gaokun-buildbot";
    rev = "fd67d3549510ae90869cdd1e552bb41d0fb09da3";
    hash = "sha256-GlvEG5n48xjocNQ6XxYSuelZx6NbsKfX5G4B0gsZQfU=";
  };

  firmwareRoot = "qcom/sc8280xp/HUAWEI/gaokun3";
  topologyAlias = "qcom/sc8280xp/SC8280XP-HUAWEI-GAOKUN3-tplg.bin";
  firmwareFiles = [
    "adspr.jsn"
    "adspua.jsn"
    "battmgr.jsn"
    "cdspr.jsn"
    "qcadsp8280.mbn"
    "qccdsp8280.mbn"
    "qcdxkmsuc8280.mbn"
    "qcslpi8280.mbn"
    "qcvss8280.mbn"
  ];
in
stdenvNoCC.mkDerivation {
  pname = "linux-firmware-gaokun3";
  version = "0.1.0-fd67d35";
  inherit src;

  dontBuild = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib/firmware/${firmwareRoot}"

    ${lib.concatMapStringsSep "\n" (file: ''
      install -Dm0444 "$src/firmware/${firmwareRoot}/${file}" \
        "$out/lib/firmware/${firmwareRoot}/${file}"
    '') firmwareFiles}

    runHook postInstall
  '';

  doInstallCheck = true;

  installCheckPhase = ''
    runHook preInstallCheck

    test -d "$out/lib/firmware/${firmwareRoot}"
    ${lib.concatMapStringsSep "\n" (file: ''
      test -s "$out/lib/firmware/${firmwareRoot}/${file}"
    '') firmwareFiles}

    # 音频拓扑由独立的BSD许可包提供，不能重新混入这个专有固件输出。
    test ! -e "$out/lib/firmware/${firmwareRoot}/audioreach-tplg.bin"
    test ! -e "$out/lib/firmware/${topologyAlias}"

    runHook postInstallCheck
  '';

  meta = {
    description = "Model-specific non-topology firmware for the Huawei MateBook E Go 2023 (gaokun3)";
    homepage = "https://github.com/gaokun3-dev/nixos-gaokun3";
    license = lib.licenses.unfreeRedistributable;
    platforms = lib.platforms.linux;
  };
}
