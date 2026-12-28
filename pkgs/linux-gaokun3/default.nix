{
  buildLinux,
  fetchFromGitHub,
  lib,
  ...
}@args:
let
  pins = import ./pins.nix;
in
buildLinux (
  {
    pname = "linux-gaokun3";
    version = "${pins.version}-${pins.packageRevision}";

    src = fetchFromGitHub {
      inherit (pins)
        owner
        repo
        rev
        hash
        ;
    };

    # 代码树已经由 CI 重放补丁，板级配置和驱动默认值以
    # gaokun3_defconfig 为准。
    defconfig = "gaokun3_defconfig";
    enableCommonConfig = true;
    buildDTBs = true;

    kernelPatches = args.kernelPatches or [ ];

    modDirVersion = "${pins.version}${pins.localVersion}";
    structuredExtraConfig = import ./config { inherit lib pins; };

    extraMeta = {
      description = "Linux kernel for Huawei MateBook E Go 2023 (gaokun3 / SC8280XP)";
      homepage = "https://github.com/gaokun3/linux";
      license = lib.licenses.gpl2Only;
      platforms = lib.platforms.aarch64;
    };
  }
  // lib.optionalAttrs (args ? randstructSeed) {
    inherit (args) randstructSeed;
  }
  // lib.optionalAttrs (args ? features) {
    inherit (args) features;
  }
)
