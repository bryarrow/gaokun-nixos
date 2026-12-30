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

  # 在固定输出派生中向Windows Update换取短期URL，只保留7个CAB。最终递归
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

          outputHash = "sha256-kcZZb8ZHer8t58EJ/uqcCu3TgQw6b/9+GvwzSZRpqMg=";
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

  # hexagonrpcd以只读方式服务的SLPI数据根目录。放在share而非lib/firmware，
  # 避免被NixOS固件压缩流程处理；内容由hexagonrpcd-root.sha256逐文件校验。
  sensorRoot = "share/gaokun3/hexagonrpcd-root";
  sensorSocinfoFiles = [
    "hw_platform"
    "platform_subtype"
    "platform_subtype_id"
    "platform_version"
    "revision"
    "soc_id"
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
      qcslpi8280.mbn RSCS.bin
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

    # SLPI传感器数据：RSCS.bin来自scss驱动包，传感器注册表配置与SoC标识来自
    # qcsensorsconfigqrd8280.cab。后者由Windows编译，文本文件使用CRLF行尾，
    # 而hexagonrpcd按字节原样读取，因此统一转换为LF。
    root="$out/${sensorRoot}"
    mkdir -p "$work/sensors"
    bsdtar -xf "$src/qcsensorsconfigqrd8280.cab" -C "$work/sensors" \
      '*.json' sns_reg_config ${lib.escapeShellArgs sensorSocinfoFiles}

    install -Dm0444 "$work/RSCS.bin" "$root/dsp/sdsp/RSCS.bin"
    for file in "$work"/sensors/*.json; do
      tr -d '\r' < "$file" > "$work/clean"
      install -Dm0444 "$work/clean" "$root/sensors/config/$(basename "$file")"
    done
    tr -d '\r' < "$work/sensors/sns_reg_config" > "$work/clean"
    install -Dm0444 "$work/clean" "$root/sensors/sns_reg.conf"
    ${lib.concatMapStringsSep "\n" (file: ''
      tr -d '\r' < "$work/sensors/${file}" > "$work/clean"
      install -Dm0444 "$work/clean" "$root/socinfo/${file}"
    '') sensorSocinfoFiles}
    # 空注册表使SLPI回退到默认启用的传感器；hexagonrpcd只读服务该文件。
    install -Dm0444 /dev/null "$root/sensors/registry/registry"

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

    # 校验SLPI传感器数据根目录的文件集合与内容，防止CAB内容变化后静默漂移。
    (cd "$out/${sensorRoot}" && sha256sum --strict -c ${./hexagonrpcd-root.sha256})
    test "$(find "$out/${sensorRoot}" -type f | wc -l)" = "$(wc -l < ${./hexagonrpcd-root.sha256})"

    # 音频拓扑由独立的BSD许可包提供，不能重新混入这个专有固件输出。
    test ! -e "$out/lib/firmware/${firmwareRoot}/audioreach-tplg.bin"
    test ! -e "$out/lib/firmware/${topologyAlias}"

    runHook postInstallCheck
  '';

  meta = {
    description = "Model-specific non-topology firmware and SLPI sensor data for the Huawei MateBook E Go 2023 (gaokun3)";
    homepage = "https://github.com/gaokun3/gaokun-nixos";
    license = lib.licenses.unfree;
    platforms = lib.platforms.linux;
  };
}
