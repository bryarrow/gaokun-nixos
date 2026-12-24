{
  cacert,
  lib,
  libarchive,
  python3,
  runCommandWith,
  stdenvNoCC,
}:
let
  version = "200.0.10.0";

  # 在固定输出派生中向Windows Update换取短期URL，只保留4个CAB。最终递归
  # 哈希锁定CAB名称和内容，避免直接固定会过期的微软签名URL。
  uupSources =
    runCommandWith
      {
        name = "linux-firmware-gaokun3-uup-${version}";
        stdenv = stdenvNoCC;
        derivationArgs = {
          nativeBuildInputs = [
            cacert
            python3
          ];

          outputHash = "sha256-OfX5cYUZg1fGcNPKqmLUJLJxGmi74H8mQJUorBFR72Y=";
          outputHashMode = "recursive";
        };
      }
      ''
        export SSL_CERT_FILE=${cacert}/etc/ssl/certs/ca-bundle.crt
        python3 ${./fetch-uup.py} "$out"
      '';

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
  inherit version;

  src = uupSources;

  nativeBuildInputs = [ libarchive ];

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    work="$TMPDIR/extract"
    mkdir -p "$work" "$out/lib/firmware/${firmwareRoot}"

    bsdtar -xf "$src/qcsubsys_ext_adsp8280.cab" -C "$work" \
      adspr.jsn adspua.jsn battmgr.jsn qcadsp8280.mbn
    bsdtar -xf "$src/qcsubsys_ext_cdsp8280.cab" -C "$work" \
      cdspr.jsn qccdsp8280.mbn
    bsdtar -xf "$src/qcsubsys_ext_scss8280.cab" -C "$work" \
      qcslpi8280.mbn
    bsdtar -xf "$src/qcdx8280.cab" -C "$work" \
      qcdxkmsuc8280.mbn qcvss8280.mbn

    ${lib.concatMapStringsSep "\n" (file: ''
      install -Dm0444 "$work/${file}" \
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
