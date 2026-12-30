# libfprint-gaokun3

基于`nixpkgs`的`libfprint`构建，源码固定为
[gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun)，为华为
MateBook E Go 2023（gaokun3）提供支持Goodix GDIX5125与FocalTech FTE7001的
`gaokun3_fpcmd`驱动。

## 来源与许可

- 源码仓库：[gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun)（分支`v1.94.10-gaokun3`）
- 固定提交：`b4cbbd63aa272876df2a744613b678811c83c96b`
- 许可证：LGPL-2.1-or-later（`lib.licenses.lgpl21Plus`）

`gaokun3_fpcmd`不在上游的`all`驱动列表中，因此构建时显式启用
`gaokun3_fpcmd,virtual_image,virtual_device,virtual_device_storage`。保留
virtual驱动是为了让`libfprint-gaokun3`自身以及`fprintd`的测试套件可以完整运行。

## 运行时配置与GPIO覆盖

`gaokun3_fpcmd`通过内核`CONFIG_GAOKUN3_FPCMD`提供的`/dev/gaokun3_fpcmd`和TLMM
GPIO控制器（`f100000.pinctrl`）通信。`overlays/default.nix`会在`aarch64-linux`
上将`pkgs.libfprint`覆写为本包；在`modules/gaokun3.nix`中，只有用户显式启用
`services.fprintd.enable = true`时才会为`fprintd.service`注入
`FP_GAOKUN3_FPCMD=/dev/gaokun3_fpcmd`和`DeviceAllow`（参考
[gaokun3/fprintd-gaokun-config](https://github.com/gaokun3/fprintd-gaokun-config)
提交`959e0b8ab2ea3cec4fe2ac3e07481e58f3954c62`），并通过`systemd.tmpfiles.rules`
将`/vendor/firmware/fingerpr.mbn`与`/vendor/firmware/gaokun3-goodix-cfg.bin`
链接到[`linux-firmware-gaokun3`](../linux-firmware-gaokun3/README.md)中的未压缩
固件文件供内核`qcom_qseecom_fpcmd`加载。

如果内核升级后`f100000.pinctrl`对应的`gpiochip`编号不再是`gpiochip4`，可通过
`gpiodetect`确认实际设备名，并在用户配置中覆盖环境变量和沙箱放行规则：

```nix
systemd.services.fprintd = {
  environment.FP_GAOKUN3_GPIOCHIP = "/dev/gpiochipX";
  serviceConfig.DeviceAllow = [ "/dev/gpiochipX rw" ];
};
```

## 验证与更新

构建并运行包检查：

```sh
nix build .#libfprint-gaokun3
nix build .#checks.aarch64-linux.libfprint-gaokun3
```

构建检查验证驱动编入、`fprintd`链接与单元测试。在华为MateBook E Go 2023设备上
启用`services.fprintd.enable = true;`后，`fprintd-enroll`与`fprintd-verify`
指纹录入和验证流程已实测正常。

更新上游提交时，在`default.nix`中同步更新`version`、`rev`和`hash`，检查上游
`meson.build`中驱动名称或依赖是否变化，并同步更新本文件记录。
