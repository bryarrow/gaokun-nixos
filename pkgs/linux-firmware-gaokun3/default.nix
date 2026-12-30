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

  # 在固定输出派生中向Windows Update换取短期URL，只保留6个CAB。最终递归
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

          outputHash = "sha256-Q+P+iSZkWKfPdbE0MlcKDt/u8v91J8wJ43zVOWdL6xo=";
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
    "fingerpr.mbn"
    "gaokun3-goodix-cfg.bin"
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
    bsdtar -xf "$src/qctreeextoem8280.cab" -C "$work" \
      fingerpr.mbn
    bsdtar -xf "$src/gfspi.cab" -C "$work" \
      gfspi.dll

    # 从Goodix Windows驱动（gfspi.dll）偏移0x83e5e处截取224字节的sensor type 14
    # 配置模板，供内核qcom_qseecom_fpcmd的Goodix GDIX5125路径使用。
    dd if="$work/gfspi.dll" of="$work/gaokun3-goodix-cfg.bin" \
      bs=1 skip=540254 count=224 status=none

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

    # 校验指纹TA镜像与Goodix 224字节配置模板，确保与内核qcom_qseecom_fpcmd ABI一致。
    sha256sum -c - <<EOF
    b081543c7b6ae4360969007836747601e8c48ec48a8335a5479e45ec0e34355a  $out/lib/firmware/${firmwareRoot}/fingerpr.mbn
    273537378e759cc19b829c6c5a3b5226da603b55f96be6bcdf9a2e66c6c26725  $out/lib/firmware/${firmwareRoot}/gaokun3-goodix-cfg.bin
    EOF

    # 音频拓扑由独立的BSD许可包提供，不能重新混入这个专有固件输出。
    test ! -e "$out/lib/firmware/${firmwareRoot}/audioreach-tplg.bin"
    test ! -e "$out/lib/firmware/${topologyAlias}"

    runHook postInstallCheck
  '';

  meta = {
    description = "Model-specific non-topology firmware for the Huawei MateBook E Go 2023 (gaokun3)";
    homepage = "https://github.com/gaokun3/nixos-gaokun3";
    license = lib.licenses.unfree;
    platforms = lib.platforms.linux;
  };
}
