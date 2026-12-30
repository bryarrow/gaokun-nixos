{
  iio-sensor-proxy,
  libssc-gaokun3,
}:
(iio-sensor-proxy.override { libssc = libssc-gaokun3; }).overrideAttrs (oldAttrs: {
  pname = "iio-sensor-proxy-gaokun3";

  patches = (oldAttrs.patches or [ ]) ++ [
    ./0001-discover-sensors-before-owning-dbus-name.patch
    ./0002-ssc-guard-null-error-and-cleanup.patch
  ];

  # 上游80-iio-sensor-proxy.rules只为fastrpc-sdsp*标记ssc-light与ssc-compass，
  # 不会启用SSC加速度计。附加规则随软件包安装，由
  # hardware.sensor.iio.package经services.udev.packages自动生效。
  postInstall = (oldAttrs.postInstall or "") + ''
    install -Dm0444 ${./99-gaokun3-sensors.rules} \
      "$out/lib/udev/rules.d/99-gaokun3-sensors.rules"
  '';

  meta = oldAttrs.meta // {
    description = "iio-sensor-proxy with SSC accelerometer enabled on the Huawei MateBook E Go 2023 (gaokun3) SLPI";
  };
})
