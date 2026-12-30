{
  fetchFromGitHub,
  lib,
  libfprint,
}:
libfprint.overrideAttrs (oldAttrs: {
  pname = "libfprint-gaokun3";
  version = "1.94.10-gaokun3";

  src = fetchFromGitHub {
    owner = "gaokun3";
    repo = "libfprint-gaokun";
    rev = "b4cbbd63aa272876df2a744613b678811c83c96b";
    hash = "sha256-8OdGS8BjZkMajCP/X5wPnVMh6RlGhCMRGG2PhHWlcgI=";
  };

  mesonFlags = [
    "-Dudev_rules_dir=${placeholder "out"}/lib/udev/rules.d"
    # 上游all列表不包含gaokun3_fpcmd；保留virtual驱动以便libfprint与fprintd测试运行。
    "-Ddrivers=gaokun3_fpcmd,virtual_image,virtual_device,virtual_device_storage"
    "-Dudev_hwdb_dir=${placeholder "out"}/lib/udev/hwdb.d"
  ];

  meta = oldAttrs.meta // {
    homepage = "https://github.com/gaokun3/libfprint-gaokun";
    description = "libfprint with the Huawei MateBook E Go 2023 (gaokun3) Goodix GDIX5125 and FocalTech FTE7001 driver";
    license = lib.licenses.lgpl21Plus;
  };
})
