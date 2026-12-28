{
  nixpkgs,
  self,
  system ? "aarch64-linux",
}:
let
  installer = nixpkgs.lib.nixosSystem {
    inherit system;
    specialArgs = {
      nixpkgsSource = nixpkgs.outPath;
    };
    modules = [
      {
        nixpkgs.config.allowUnfreePredicate =
          pkg:
          builtins.elem (nixpkgs.lib.getName pkg) [
            "linux-firmware-gaokun3"
          ];
        nixpkgs.overlays = [ self.overlays.default ];
      }
      "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix"
      ../../modules/installer.nix
    ];
  };
in
installer.config.system.build.isoImage.overrideAttrs (_: {
  passthru = {
    inherit installer;
  };
})
