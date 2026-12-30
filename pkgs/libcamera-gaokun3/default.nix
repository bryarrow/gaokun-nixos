{
  fetchFromGitHub,
  lib,
  libcamera,
}:
(libcamera.override {
  withTracing = false;
}).overrideAttrs
  (oldAttrs: {
    pname = "libcamera-gaokun3";
    version = "0.8.0-gaokun3";

    src = fetchFromGitHub {
      owner = "gaokun3";
      repo = "libcamera-gaokun";
      rev = "6917cadabeed818211333c0ec9655146cd7d79b1";
      hash = "sha256-mhhjj48d98e20a6DHC2q3DD6az6rXrJfjHxQvwNS6tI=";
    };

    mesonFlags =
      lib.mapAttrsToList lib.mesonEnable {
        cam = true;
        v4l2 = true;
        gstreamer = true;
        udev = true;
        softisp-gpu = true;
        tracing = false;
        pycamera = false;
        qcam = false;
        apps-output-dng = false;
        cam-output-sdl2 = false;
        cam-jpeg = false;
        libunwind = false;
        libdw = false;
        lc-compliance = false;
        documentation = false;
        rpi-awb-nn = false;
      }
      ++ [
        # 让LIBCAMERA_SYSCONF_DIR指向/etc/libcamera，而非只读store路径。
        (lib.mesonOption "sysconfdir" "/etc")
        (lib.mesonOption "pipelines" "qcom-ife,simple,uvcvideo")
        (lib.mesonOption "ipas" "qcom-ife,softisp")
        (lib.mesonBool "test" false)
        (lib.mesonBool "werror" false)
      ];

    env = (oldAttrs.env or { }) // {
      NIX_CFLAGS_COMPILE = "-Wno-error=deprecated-declarations -Wno-error=format-security";
    };

    passthru = removeAttrs (oldAttrs.passthru or { }) [
      "updateScript"
      "tests"
    ];

    meta = oldAttrs.meta // {
      description = "libcamera with the Qualcomm CAMSS/IFE (qcom-ife) hardware ISP pipeline for Huawei MateBook E Go 2023 (gaokun3)";
      homepage = "https://github.com/gaokun3/libcamera-gaokun";
      downloadPage = "https://github.com/gaokun3/libcamera-gaokun";
      license = [
        lib.licenses.lgpl21Plus
        lib.licenses.gpl2Plus
        lib.licenses.asl20
      ];
    };
  })
