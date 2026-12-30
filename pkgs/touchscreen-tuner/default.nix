{
  desktop-file-utils,
  gtk4,
  lib,
  librsvg,
  pkg-config,
  polkit,
  rustPlatform,
}:

rustPlatform.buildRustPackage {
  pname = "touchscreen-tuner";
  version = "0.2.0";

  src = lib.cleanSource ./.;

  cargoLock.lockFile = ./Cargo.lock;

  nativeBuildInputs = [
    desktop-file-utils
    librsvg
    pkg-config
  ];

  buildInputs = [
    gtk4
    polkit
  ];

  # 将pkexec路径写入GUI；提权helper仍不读取任何用户环境变量。
  env.PKEXEC_PATH = "${polkit}/bin/pkexec";

  # cargo/rustc会把构建工作目录写入两个二进制的调试与panic元数据。Nix每次构建的
  # NIX_BUILD_TOP都不同，必须统一映射到固定的/build前缀，才能保证输出可复现。
  preBuild = ''
    export RUSTFLAGS="''${RUSTFLAGS-} --remap-path-prefix=$NIX_BUILD_TOP=/build"
  '';

  postInstall = ''
    install -Dm0644 assets/touchscreen-tune.desktop \
      "$out/share/applications/touchscreen-tune.desktop"
    install -Dm0644 assets/touchscreen-tune.svg \
      "$out/share/icons/hicolor/scalable/apps/touchscreen-tune.svg"
    ln -s touchscreen-tune.svg \
      "$out/share/icons/hicolor/scalable/apps/org.gaokun3.TouchscreenTune.svg"
    install -Dm0644 assets/touchscreen-tune.svg \
      "$out/share/pixmaps/touchscreen-tune.svg"

    for size in 48 64 128 256; do
      icon_dir="$out/share/icons/hicolor/''${size}x''${size}/apps"
      install -d "$icon_dir"
      rsvg-convert -w "$size" -h "$size" assets/touchscreen-tune.svg \
        -o "$icon_dir/touchscreen-tune.png"
      ln -s touchscreen-tune.png \
        "$icon_dir/org.gaokun3.TouchscreenTune.png"
    done

    substituteInPlace "$out/share/applications/touchscreen-tune.desktop" \
      --replace-fail '@out@' "$out"
    desktop-file-validate "$out/share/applications/touchscreen-tune.desktop"
  '';

  meta = {
    description = "GTK4 parameter tuner for the Himax HX83121A touchscreen driver";
    homepage = "https://github.com/gaokun3/gaokun-nixos";
    license = lib.licenses.gpl2Only;
    mainProgram = "touchscreen-tune";
    platforms = lib.platforms.linux;
  };
}
