# touchscreen-tuner

`touchscreen-tuner`为Himax HX83121A触摸控制器提供GTK4参数调节界面。程序扫描
`/sys/bus/spi/devices/*/algo`，读取驱动公开的参数，并把用户修改的草稿交给独立的
提权helper写入。完整接口和写入约束见[INTERFACE.md](INTERFACE.md)。

本包从零使用Rust和纯GTK4实现，不依赖libadwaita、Python、Qt或其他图形工具包，
也不从既有触控调参项目获取源码；采用本仓库的`GPL-2.0-only`许可。

## 权限边界

图形界面以普通用户权限运行，只读取sysfs。点击“应用修改”时，界面以绝对路径经
`pkexec`启动`gaokun-touchscreen-helper`，一次提交全部已修改参数。helper不依赖
GTK，也不读取用户环境变量。

helper在写入前验证：

- 规范设备目录确实来自当前`/sys/bus/spi/devices/*/algo`扫描结果；
- 参数名位于编译期白名单；
- 数值可以按参数的无符号或有符号类型解析，并满足驱动范围和额外上限；
- 请求没有空值、重复参数或多余参数。

只有整批输入校验成功后，helper才会向对应参数文件写入十进制整数。sysfs修改仅在
当前内核驱动生命周期内有效，驱动重新加载或系统重启后不会保留。

## 界面行为

程序可以自动发现一个或多个设备。每个设备按参数分组显示当前值；布尔项使用开关，
整数项使用带上下界的数字输入控件。用户可以刷新、放弃草稿或应用修改。未发生修改
时不会启动提权进程；应用成功后程序重新读取设备状态。

固定7.4内核提供的`coord_scale`显示在状态区域，`stats`显示在可展开的诊断区域。
旧版驱动没有这些只读文件时，界面显示“无法读取”并继续加载其他参数。
`contacts_log`和其他未列入接口规格的sysfs文件不会进入可编辑表单。

## 输出

```text
bin/touchscreen-tune
bin/gaokun-touchscreen-helper
share/applications/touchscreen-tune.desktop
share/icons/hicolor/scalable/apps/touchscreen-tune.svg
```

## 构建与验证

```sh
nix build .#touchscreen-tuner
nix build .#checks.aarch64-linux.touchscreen-tuner
```

自动化测试覆盖设备发现、规范路径校验、参数解析、类型与范围限制、重复参数拒绝，
以及整批校验失败时不产生任何写入。图形界面、Polkit认证和实际触摸参数调节已在
华为MateBook E Go 2023设备上实测正常。
