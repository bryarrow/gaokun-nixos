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

程序自动发现一个或多个设备，采用左侧分组导航加右侧参数卡片布局：

- 左侧提供“全部参数”“已修改”“诊断信息”以及按驱动处理流水线排列的12个参数分组，
  并支持按英文参数名、中文标题或说明关键词实时搜索；
- 每项参数展示中文名称、sysfs键名、数据类型、驱动默认值以及功能说明；布尔项使用
  开关，整数项使用带上下界的数字输入控件，模式枚举项实时显示当前模式含义；
- 修改后的参数会高亮标出原值并支持单项恢复，工具栏提供“恢复驱动默认值”（按当前
  `coord_scale`填入驱动默认草稿），分组导航栏和“应用修改”按钮同步显示待提交数量；
  未发生修改时不启动提权进程；
- 底部状态栏显示加载、校验、认证与写入反馈；应用修改时在后台等待Polkit认证以保持
  界面响应，成功后重新读取设备状态，失败或取消认证时保留未成功写入的草稿并显示错误
  信息；
- 固定7.4内核提供的只读`coord_scale`显示在顶部状态区域与诊断视图，`stats`和
  `contacts_log`展示在只读“诊断信息”页面。旧版驱动缺少这些文件时显示“无法读取”
  并继续加载其他参数。未列入接口规格的sysfs文件不会进入可编辑表单。

## 桌面入口与图标

桌面入口声明`StartupWMClass=org.gaokun3.TouchscreenTune`以匹配GTK4应用的
Wayland `app_id`，同时提供中英文名称与检索关键词。构建阶段从矢量图标生成多尺寸
PNG图标并建立`org.gaokun3.TouchscreenTune`图标别名；窗口启动时也会将包内
`share/icons`加入GTK图标搜索路径。

## 输出

```text
bin/touchscreen-tune
bin/gaokun-touchscreen-helper
share/applications/touchscreen-tune.desktop
share/icons/hicolor/scalable/apps/touchscreen-tune.svg
share/icons/hicolor/scalable/apps/org.gaokun3.TouchscreenTune.svg
share/icons/hicolor/{48x48,64x64,128x128,256x256}/apps/touchscreen-tune.png
share/icons/hicolor/{48x48,64x64,128x128,256x256}/apps/org.gaokun3.TouchscreenTune.png
share/pixmaps/touchscreen-tune.svg
```

## 构建与验证

```sh
nix build .#touchscreen-tuner
nix build .#checks.aarch64-linux.touchscreen-tuner
```

自动化测试覆盖设备发现、规范路径校验、参数解析、类型与范围限制、重复参数拒绝、
元数据与模式说明完整性，以及整批校验失败时不产生任何写入。
