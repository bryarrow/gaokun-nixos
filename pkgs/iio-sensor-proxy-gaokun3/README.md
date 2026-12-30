# iio-sensor-proxy-gaokun3

为华为MateBook E Go 2023（`gaokun3` / SC8280XP）构建的`iio-sensor-proxy`独立包，将高通SLPI/SSC环境光与加速度计数据通过`net.hadess.SensorProxy` D-Bus接口提供给桌面环境。

## 相对上游的变更

本包基于nixpkgs中的`iio-sensor-proxy`（`3.9`，已启用`-Dssc-support=enabled`）：

1. 通过`.override { libssc = libssc-gaokun3; }`链接[`libssc-gaokun3`](../libssc-gaokun3/README.md)；
2. 附加两项补丁：
   - `0001-discover-sensors-before-owning-dbus-name.patch`：将初始传感器发现与驱动打开移到`setup_dbus()`之前，避免`libssc`同步等待SLPI期间派发主循环导致桌面客户端在驱动就绪前提前调用`Claim*`、进而使轮询永久无法启动；
   - `0002-ssc-guard-null-error-and-cleanup.patch`：将SSC驱动的`set_polling()`改为调用`libssc`异步`*_open()`/`*_close()`（带序号与`GCancellable`），避免D-Bus处理期间通过`*_sync()`嵌套重入主循环互相取消，并对`error->message`判空、在真正启用失败时清理`measurement_id`。
3. 随包安装来自[gaokun3/packages](https://github.com/gaokun3/packages)的`99-gaokun3-sensors.rules`至`$out/lib/udev/rules.d/`：
   - 上游`80-iio-sensor-proxy.rules`只为`fastrpc-sdsp*`附加了`ssc-light`和`ssc-compass`；
   - `99-gaokun3-sensors.rules`补充`ENV{IIO_SENSOR_PROXY_TYPE}+="ssc-accel"`启用SDSP加速度计（方向感应），并设置`ENV{ACCEL_MOUNT_MATRIX}="0,1,0;-1,0,0;0,0,1"`修正固件返回全0挂载矩阵（回退单位矩阵）导致的90°偏移。

## 接入与覆盖

- 以独立包名`iio-sensor-proxy-gaokun3`在`packages.aarch64-linux`与`overlays.default`中暴露，不覆写上游`pkgs.iio-sensor-proxy`；
- `modules/gaokun3.nix`默认设置`hardware.sensor.iio.enable = lib.mkDefault true`与`hardware.sensor.iio.package = lib.mkDefault pkgs.iio-sensor-proxy-gaokun3`；
- 如需关闭整条传感器链路（含`hexagonrpcd`、`fastrpc`模块加载及udev规则），在用户配置中设置`hardware.sensor.iio.enable = false`即可；如需换回上游包，直接覆盖`hardware.sensor.iio.package = pkgs.iio-sensor-proxy`。

## 许可证

沿用上游`iio-sensor-proxy`的`GPL-3.0`许可证（见上游源码树许可文件）。

## 验证

```sh
nix build .#iio-sensor-proxy-gaokun3
nix build .#checks.aarch64-linux.sensors-stack
```

上机后可运行`monitor-sensor`观察环境光与屏幕方向变化，并结合`systemctl status hexagonrpcd.service iio-sensor-proxy.service`确认运行状态。
