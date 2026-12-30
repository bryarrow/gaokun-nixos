# hexagonrpc-gaokun3

为华为MateBook E Go 2023（`gaokun3` / SC8280XP）构建的`hexagonrpc`独立包，用于通过FastRPC向SLPI（SDSP）协处理器提供只读传感器配置与伴随数据。

本包基于nixpkgs中的`hexagonrpc`（`0.5.0`，上游为[linux-msm/hexagonrpc](https://github.com/linux-msm/hexagonrpc)），仅附加一项来自[gaokun3/packages](https://github.com/gaokun3/packages)的补丁：

- `0001-hexagonfs-strip-cr.patch`（作者Vahiru）：华为MateBook E Go的SLPI固件在Windows下编译，经FastRPC打开文件时每个路径段末尾都会附带`\r`（CR）；补丁在`copy_segment_and_advance()`中剥离末尾CR，使SLPI能正常读取只读根目录中的传感器注册表与JSON配置。

## 输出与接入

- 输出`$out/bin/hexagonrpcd`（以及`$tools/bin/sscregistrygen`）；
- 以独立包名`hexagonrpc-gaokun3`在`packages.aarch64-linux`与`overlays.default`中暴露，不覆写上游`pkgs.hexagonrpc`；
- 当`hardware.sensor.iio.enable`为`true`（`nixosModules.gaokun3`默认开启）时，`modules/gaokun3.nix`会以低权限`fastrpc`系统用户启动`hexagonrpcd.service`，挂载`${pkgs.linux-firmware-gaokun3}/share/gaokun3/hexagonrpcd-root`。

## 许可证

沿用上游`hexagonrpc`的`GPL-3.0-only`许可证（见上游源码树许可文件）。

## 验证

```sh
nix build .#hexagonrpc-gaokun3
nix build .#checks.aarch64-linux.sensors-stack
```
