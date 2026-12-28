# HX83121A 触控调参接口说明

本文是触控调参工具的唯一实现依据。实现不得读取或复用仓库中先前的触控调参
实现，也不得获取其他项目的触控调参源码。

## 1. 运行环境与设备接口

工具服务于 Himax HX83121A SPI 触摸控制器对应的 NixOS 设备。内核驱动在每个
SPI 控制器设备下暴露 `algo` 参数组，通常位于：

```text
/sys/bus/spi/devices/spi0.0/algo
```

程序必须通过扫描 `/sys/bus/spi/devices/*/algo` 查找设备，不能只依赖上述固定
路径。若发现多个候选，界面允许用户选择；若没有候选，应显示明确错误，并在用户
刷新后重新扫描。候选目录必须包含`peak_threshold`。固定7.4内核还提供`stats`与
`coord_scale`，但旧版驱动可以没有这两个诊断或只读文件，因此它们不能作为设备发现
的必要条件；文件缺失时界面应显示“无法读取”，同时继续加载其他参数。

参数文件使用十进制 ASCII 文本。读取值带换行；写入可以附带一个换行。布尔值以
`0` 或 `1` 表示。参数修改仅在内核驱动生命周期内有效，驱动重新加载或系统重启后
会丢失。

## 2. 可写参数

除特别说明外，参数范围由内核整型类型决定：

- `bool`：`0..=1`；
- `u8`：`0..=255`；
- `u16`：`0..=65535`；
- `s16`：`-32768..=32767`；
- `s32`：`-2147483648..=2147483647`。

驱动额外限制以下参数：`baseline_mode` 为 `0..=2`，`cmf_mode` 为 `0..=3`，
`peak_merge_radius` 为 `0..=5`，`hand_margin` 为 `0..=8`，
`hand_hold_frames` 为 `0..=120`，`hand_land_frames` 为 `0..=60`，
`hand_land_dist` 为 `0..=60`，`edge_comp_mode` 和 `edge_peak_mode` 均为
`0..=1`。

界面至少提供以下参数，并按相同分组展示：

| 分组 | 参数 | 类型 |
| --- | --- | --- |
| 基线 | `baseline_mode` | `u8` |
| 基线 | `baseline_fw_finger` | `bool` |
| 基线 | `baseline_gate` | `s16` |
| 共模滤波 | `cmf_enabled` | `bool` |
| 共模滤波 | `cmf_mode` | `u8` |
| 共模滤波 | `cmf_exclusion` | `s16` |
| 共模滤波 | `cmf_max_correction` | `s16` |
| 时间滤波 | `iir_enabled` | `bool` |
| 时间滤波 | `iir_decay_weight` | `u16` |
| 时间滤波 | `iir_decay_step` | `u16` |
| 时间滤波 | `iir_noise_floor` | `s16` |
| 时间滤波 | `iir_gate_floor` | `s16` |
| 时间滤波 | `iir_gate_ratio_q8` | `u8` |
| 检测 | `macro_threshold` | `s16` |
| 检测 | `peak_threshold` | `s16` |
| 检测 | `peak_edge_threshold` | `s16` |
| 检测 | `peak_drift_limit` | `s16` |
| 检测 | `peak_merge_radius` | `u8` |
| 检测 | `min_area` | `u8` |
| 检测 | `iso_nbr_ratio_q8` | `u16` |
| 检测 | `edge_min_area` | `u8` |
| 手掌 | `palm_enabled` | `bool` |
| 手掌 | `palm_zone_scan` | `bool` |
| 手掌 | `palm_contact_area` | `u16` |
| 手掌 | `palm_area_threshold` | `u8` |
| 手掌 | `palm_signal_threshold` | `s32` |
| 手掌 | `palm_density_low` | `s16` |
| 手掌区域 | `hand_enabled` | `bool` |
| 手掌区域 | `hand_margin` | `u8` |
| 手掌区域 | `hand_hold_frames` | `u8` |
| 手掌区域 | `hand_land_frames` | `u8` |
| 手掌区域 | `hand_land_dist` | `u8` |
| 输出 | `pressure_enabled` | `bool` |
| 边缘补偿 | `edge_comp_enabled` | `bool` |
| 边缘补偿 | `edge_boost_pct` | `s16` |
| 边缘补偿 | `edge_push_q8` | `s16` |
| 边缘补偿 | `edge_blend_q8` | `s16` |
| 边缘补偿 | `edge_comp_mode` | `u8` |
| 边缘补偿 | `edge_peak_mode` | `u8` |
| 边缘补偿 | `zone_split` | `bool` |
| 跟踪 | `track_dist2_max` | `s32` |
| 跟踪 | `track_lost_frames` | `u8` |
| 跟踪 | `track_fw_lost_frames` | `u8` |
| 跟踪 | `debounce_base` | `u8` |
| 跟踪 | `ghost_row_filter` | `bool` |
| 跟踪 | `debounce_strong` | `s32` |
| 跟踪 | `track_min_signal` | `s32` |
| 跟踪 | `track_smoothing` | `bool` |
| 跟踪 | `track_active_guard` | `bool` |
| 跟踪 | `track_start_debounce` | `u8` |
| 跟踪 | `track_jump_dist2` | `s32` |
| 快速点击 | `track_tap_radius` | `s32` |
| 快速点击 | `track_tap_speed` | `s32` |
| 快速点击 | `track_tap_hard` | `s32` |
| 快速点击 | `track_tap_fall` | `s32` |
| 快速点击 | `track_tap_floor` | `s32` |
| 快速点击 | `track_tap_snap` | `bool` |
| 坐标滤波 | `track_filter_mincutoff` | `s32` |
| 坐标滤波 | `track_filter_beta` | `s32` |
| 坐标滤波 | `track_filter_dcutoff` | `s32` |
| 控制器 | `idle_ms` | `s32` |

只读项 `coord_scale` 显示在状态区域。`stats` 和 `contacts_log` 可以作为诊断文本
显示，但不得提供给写接口。未知文件不得显示在可编辑表单中，也不得被写入。

## 3. 界面行为

界面使用纯 GTK4；不依赖 libadwaita，也不得嵌入或启动其他技术栈的界面进程。

普通权限启动时，界面只读取参数并允许编辑草稿，不直接写 sysfs。界面必须提供
“刷新”“放弃修改”和“应用修改”。应用时只把与当前值不同的合法草稿一次性提交；
没有修改时不启动提权进程。提交成功后重新读取全部参数；部分写入失败时逐项显示
错误并保留未成功修改的草稿。

布尔值使用开关，其他参数使用带当前值和边界检查的数字输入控件。不得使用不受
范围限制的自由文本作为参数名或值。界面应允许滚动，并能在设备缺失、参数读取失败
或权限不足时继续显示可理解的错误。首次写入需要用户通过 Polkit 认证。

## 4. 提权边界

包必须同时提供一个无 GUI 依赖的根权限 helper。GUI 只能以绝对程序路径调用
`pkexec`，由它执行该 helper；不得使用 shell、`pkexec env` 或透传任何用户环境
变量给 helper。

helper 的命令接口固定为：

```text
gaokun-touchscreen-helper --device <algo目录> set NAME=VALUE [NAME=VALUE ...]
```

helper 必须按以下顺序校验全部输入，校验失败时不得执行任何写入：

1. `--device` 必须是当前 `/sys/bus/spi/devices/*/algo` 中真实设备目录的规范路径；
2. `NAME` 必须存在于本说明第 2 节的编译期白名单；
3. `VALUE` 必须能按该参数的整数类型解析并通过第 2 节的范围检查；
4. 不得接受路径、通配符、空值、重复参数名或额外参数。

校验通过后，helper 仅把十进制整数和一个换行写入该设备 `algo` 目录中的对应文件。
helper 不读取配置文件，不执行外部程序，不加载用户指定的模块或库，也不维护网络
连接。发生写入错误时应返回非零状态并报告失败的参数名。

## 5. Nix 包契约

包名保持 `touchscreen-tuner`，保留：

```text
bin/touchscreen-tune
bin/gaokun-touchscreen-helper
share/applications/touchscreen-tune.desktop
share/icons/hicolor/scalable/apps/touchscreen-tune.svg
```

桌面入口的 `Exec` 指向包内绝对路径，`Icon=touchscreen-tune`。实现使用自有源码，
不得通过 `fetchFromGitHub` 获取原触控调参项目，不得包含 Python 文件或脚本，也不得
引入 Qt 依赖。包应提供针对参数解析、范围拒绝、设备路径校验和批处理先校验后写入
的自动化测试。

工具不负责持久化配置、自动调参、测量触摸质量、修改内核模块参数或写入任意 sysfs
属性。界面中文文本使用规范书面语。
