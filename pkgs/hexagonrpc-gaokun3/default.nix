{
  hexagonrpc,
}:
hexagonrpc.overrideAttrs (oldAttrs: {
  pname = "hexagonrpc-gaokun3";

  # version保持不变：上游src以finalAttrs.version作为标签，修改它会让源码失配。
  patches = (oldAttrs.patches or [ ]) ++ [ ./0001-hexagonfs-strip-cr.patch ];

  meta = oldAttrs.meta // {
    description = "hexagonrpc with the CR-stripping fix needed by the Huawei MateBook E Go 2023 (gaokun3) SLPI firmware";
  };
})
