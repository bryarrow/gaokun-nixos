{
  libssc,
}:
libssc.overrideAttrs (oldAttrs: {
  pname = "libssc-gaokun3";

  # version保持不变：补丁基于上游0.4.4源码树。
  patches = (oldAttrs.patches or [ ]) ++ [
    ./0001-gaokun3-continuous-ambient-light-and-retry.patch
    ./0002-fix-report-received-ctx-lifetime.patch
  ];

  meta = oldAttrs.meta // {
    description = "libssc with the TCS3701 ambient light and SLPI startup fixes for the Huawei MateBook E Go 2023 (gaokun3)";
  };
})
