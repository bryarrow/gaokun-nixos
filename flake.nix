{
  description = "NixOS support for Huawei MateBook E Go 2023 (gaokun3 / SC8280XP)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs, ... }:
    let
      lib = nixpkgs.lib;

      builtSystems = [ "aarch64-linux" ];
      devSystems = [
        "aarch64-linux"
        "x86_64-linux"
      ];

      forBuiltSystems = f: lib.genAttrs builtSystems (system: f system);
      forDevSystems = f: lib.genAttrs devSystems (system: f system);

      # UUP中的厂商固件和微软Symbol Server的tcblaunch.exe均不可公开再分发，只允许用户显式启用。
      allowUnfree =
        pkg:
        builtins.elem (lib.getName pkg) [
          "linux-firmware-gaokun3"
          "tcblaunch-gaokun3"
        ];

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          config.allowUnfreePredicate = allowUnfree;
        };

    in
    {
      packages = forBuiltSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          linux-gaokun3 = pkgs.callPackage ./pkgs/linux-gaokun3 { };

          linux-firmware-gaokun3 = pkgs.callPackage ./pkgs/linux-firmware-gaokun3 { };

          audioreach-topology-gaokun3 = pkgs.callPackage ./pkgs/audioreach-topology-gaokun3 { };

          alsa-ucm-conf-gaokun3 = pkgs.callPackage ./pkgs/alsa-ucm-conf-gaokun3 { };

          patch-nvm-bdaddr = pkgs.callPackage ./pkgs/patch-nvm-bdaddr { };

          touchscreen-tuner = pkgs.callPackage ./pkgs/touchscreen-tuner { };

          libfprint-gaokun3 = pkgs.callPackage ./pkgs/libfprint-gaokun3 { };

          libcamera-gaokun3 = pkgs.callPackage ./pkgs/libcamera-gaokun3 { };

          pipewire-gaokun3 = pkgs.callPackage ./pkgs/pipewire-gaokun3 {
            inherit (self.packages.${system}) libcamera-gaokun3;
          };

          wireplumber-gaokun3 = pkgs.callPackage ./pkgs/wireplumber-gaokun3 {
            inherit (self.packages.${system}) pipewire-gaokun3;
          };

          hexagonrpc-gaokun3 = pkgs.callPackage ./pkgs/hexagonrpc-gaokun3 { };

          libssc-gaokun3 = pkgs.callPackage ./pkgs/libssc-gaokun3 { };

          iio-sensor-proxy-gaokun3 = pkgs.callPackage ./pkgs/iio-sensor-proxy-gaokun3 {
            inherit (self.packages.${system}) libssc-gaokun3;
          };

          tcblaunch-gaokun3 = pkgs.callPackage ./pkgs/tcblaunch-gaokun3 { };

          gaokun3-el2 = pkgs.callPackage ./pkgs/gaokun3-el2 { };

          installer-iso = pkgs.callPackage ./pkgs/installer-iso {
            inherit nixpkgs self;
            system = "aarch64-linux";
          };

          gaokun3 = pkgs.callPackage ./pkgs/gaokun3 { };

          # nix build 不带包名时使用，避免意外启动内核编译。
          default = self.packages.${system}.gaokun3;
        }
      );

      overlays.default = import ./overlays { inherit self; };

      nixosModules = {
        # 这个 wrapper 负责应用 overlay；显式声明 key 以确保在父配置与
        # specialisation 中同时导入 gaokun3 和 gaokun3-el2 时自动去重。
        # modules/gaokun3.nix 本身不应用 overlay。
        gaokun3 = {
          _file = ./flake.nix;
          key = "gaokun3-nixos-module-gaokun3";
          imports = [ ./modules/gaokun3.nix ];
          nixpkgs.overlays = [ self.overlays.default ];
        };

        # 已包含基础 profile，用户不需要再导入 gaokun3。
        gaokun3-el2 = {
          _file = ./flake.nix;
          key = "gaokun3-nixos-module-gaokun3-el2";
          imports = [
            self.nixosModules.gaokun3
            ./modules/gaokun3-el2.nix
          ];
        };

        default = self.nixosModules.gaokun3;
      };

      devShells = forDevSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              lychee
              nixfmt
              jujutsu
              git
            ];
          };
        }
      );

      formatter = forDevSystems (system: (pkgsFor system).nixfmt);

      checks = forDevSystems (
        system:
        import ./checks {
          inherit self system nixpkgs;
          pkgs = pkgsFor system;
        }
      );
    };
}
