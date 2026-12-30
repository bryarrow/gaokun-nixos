# libssc-gaokun3

为华为MateBook E Go 2023（`gaokun3` / SC8280XP）构建的`libssc`独立包，用于经QRTR与高通SSC（Snapdragon Sensor Core）通信，读取SLPI上报的环境光传感器（TCS3701）与加速度计（SH3001）数据。

本包基于nixpkgs中的`libssc`（`0.4.4`，上游为[DylanVanAssche/libssc](https://codeberg.org/DylanVanAssche/libssc)），附加两项补丁：

- `0001-gaokun3-continuous-ambient-light-and-retry.patch`（来自[gaokun3/packages](https://github.com/gaokun3/packages)）：
  1. 本机TCS3701注册了两个`ambient_light` SUID，默认的on-change（DRI）SUID会触发SLPI `SNS_ASSERT(req_found)`崩溃；补丁改为跳过on-change SUID并优先选用continuous SUID；
  2. 物理传感器在SLPI加载`registry`后约20秒才完成注册，补丁为`accel`与`ambient_light`增加最多30次（每秒1次）发现重试；
- `0002-fix-report-received-ctx-lifetime.patch`：
  1. 在`ssc_common_wait_sync_context()`中改用阻塞式`g_main_context_iteration(..., TRUE)`配合`g_main_context_wakeup()`，消除同步等待SLPI期间的100% CPU忙等；
  2. 在`sensor_open()`重连前、`sensor_close()`与`sensor_dispose()`中断开`priv->report_id`，改用`g_signal_connect_data()`管理`ReportReceivedContext`生命周期（断开时取消未完成`GTask`），并为`ssc_client_send()`回调独立持有`GTask`引用；
  3. 修复加速度计与环境光子类`open`/`close`回调吞掉`GError`、泄漏`SSCClient`引用、未清零`priv->report_id`以及`SignalContext`未引用`sensor`的问题。

## 输出与接入

- 输出`$out/lib/libssc.so*`及开发头文件；
- 以独立包名`libssc-gaokun3`在`packages.aarch64-linux`与`overlays.default`中暴露，不覆写上游`pkgs.libssc`，以免影响无关软件包缓存；
- 供[`iio-sensor-proxy-gaokun3`](../iio-sensor-proxy-gaokun3/README.md)链接使用。

## 许可证

沿用上游`libssc`的`GPL-3.0-only`许可证（见上游源码树许可文件）。

## 验证

```sh
nix build .#libssc-gaokun3
nix build .#checks.aarch64-linux.sensors-stack
```
