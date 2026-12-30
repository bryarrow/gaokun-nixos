{ lib, stdenvNoCC }:
stdenvNoCC.mkDerivation {
  pname = "gaokun3";
  version = "0.1.0";

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
        runHook preInstall

        mkdir -p $out/share/gaokun3
        cat > $out/share/gaokun3/README <<'EOF'
    这是一套 Huawei MateBook E Go 2023 (gaokun3) 的 NixOS 支持。

    常用命令：
      nix build .#linux-gaokun3
      nix build .#linux-firmware-gaokun3
      nix build .#audioreach-topology-gaokun3
      nix build .#installer-iso

    使用 NixOS profile：
      gaokun3.nixosModules.gaokun3
      gaokun3.nixosModules.gaokun3-el2

    详情见仓库根目录的 README.md。
    EOF

        runHook postInstall
  '';

  meta = {
    description = "Documentation stub for the gaokun3 NixOS support";
    homepage = "https://github.com/gaokun3/gaokun-nixos";
    license = lib.licenses.gpl2Only;
    platforms = lib.platforms.aarch64;
  };
}
