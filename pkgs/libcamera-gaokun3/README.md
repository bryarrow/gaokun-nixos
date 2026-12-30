# libcamera-gaokun3

基于`nixpkgs`的`libcamera`构建，源码固定为
[gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)，为华为
MateBook E Go 2023（gaokun3）提供高通CAMSS/IFE硬件ISP管线`qcom-ife`、对应IPA
模块及对焦实现。

## 来源与许可

- 源码仓库：[gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)（分支`v0.8.0-gaokun3`）
- 固定提交：`6917cadabeed818211333c0ec9655146cd7d79b1`
- 许可证：LGPL-2.1-or-later、GPL-2.0-or-later与Apache-2.0（`pipeline/qcom-ife/gaokun/*`使用Apache-2.0）

## 构建配置与IPA签名

- 启用管线：`qcom-ife,simple,uvcvideo`；启用IPA：`qcom-ife,softisp`。
- 保留`cam`、`v4l2`、`gstreamer`、`udev`与`softisp-gpu`，关闭`pycamera`、
  `lc-compliance`、`tracing`、`qcam`与文档构建。
- 显式传入`-Dsysconfdir=/etc`，确保`LIBCAMERA_SYSCONF_DIR`指向`/etc/libcamera`，
  而非只读Nix store路径。
- 复用`nixpkgs`原包的`preBuild`确定性静态密钥与`postFixup`重签名逻辑，在strip和
  RPATH修补后自动重新生成`ipa_qcom_ife.so.sign`和`ipa_soft_simple.so.sign`。

为避免覆写全局`pkgs.libcamera`与`pkgs.pipewire`破坏桌面软件的官方二进制缓存，
本包与配套的`pipewire-gaokun3`、`wireplumber-gaokun3`作为独立包暴露，并由
`modules/gaokun3.nix`通过`services.pipewire.package`和
`services.pipewire.wireplumber.package`默认接入。

## 管线优先级配置

`modules/gaokun3.nix`默认写入`/etc/libcamera/configuration.yaml`（参考
[gaokun3/libcamera-gaokun-config](https://github.com/gaokun3/libcamera-gaokun-config)
提交`451a7d1497f1702f9c33cc0c7bb30c2c3833f0b9`），优先匹配`qcom-ife`，匹配不到
时回退`simple`。

如需在单次命令中临时切换配置或管线，可使用`LIBCAMERA_CONFIG_NAME`或修改
`environment.etc."libcamera/configuration.yaml".text`覆盖默认值。

## 验证与更新

构建并运行包检查：

```sh
nix build .#libcamera-gaokun3
nix build .#pipewire-gaokun3
nix build .#wireplumber-gaokun3
nix build .#checks.aarch64-linux.libcamera-gaokun3
```

构建检查验证二进制产物、IPA签名文件、`LIBCAMERA_SYSCONF_DIR`路径以及
PipeWire/WirePlumber动态链接。前后摄像头在`qcom-ife`硬件ISP下的成像、自动曝光、
白平衡与PipeWire相机接入已在设备上实测正常；后置摄像头`s5k3l6`当前无法自动对焦
（行为与上游`gaokun3/libcamera-gaokun`实现一致）。

更新上游提交时，在`default.nix`中同步更新`version`、`rev`和`hash`，核对上游
meson选项和IPA调参文件清单，并同步更新`checks/default.nix`与本文件。
