# 开放任务

本文件记录当前已经确认但尚未解决的问题。已经完成的上机验证不在此重复记录。

## EL1在stage-2启动窗口偶发硬复位重启

**状态**：未解决

**归属层**：待定位（可能涉及内核驱动初始化、电源管理、Watchdog或固件交互）

在EL1启动路径进入stage-2启动窗口期间，设备偶发直接硬复位重启，而非产生可见的软件panic或systemd服务报错。目前尚未稳定复现最小触发条件，也尚未捕获复位前最后执行的内核/用户态操作序列。

关闭本任务需要满足：

- 通过串口/pstore/持久日志或二分隔离定位触发stage-2硬复位的具体驱动、服务或电源操作；
- 在所属层（`gaokun3/linux`或本仓库模块配置）合入修复；
- 连续多次冷启动与热重启验证不再出现stage-2偶发硬复位。

## 背光恢复服务在冷启动时失败

**状态**：未解决

**归属层**：内核面板驱动

`systemd-backlight@backlight:ae96000.dsi.0.service`由NixOS默认的systemd/udev规则在背光设备出现时启动。服务会在开机时恢复保存的亮度，但Himax HX83121A驱动可能在DSI控制器尚未上电时发送MIPI DSI亮度命令，导致向`brightness`写入合法值时返回`EINVAL`。服务失败会使系统在启动后处于`degraded`状态；显示完成后手动调节亮度可以正常工作。

修复应在`gaokun3/linux`中调整`panel-himax-hx83121a`驱动，在面板未准备好时暂存目标亮度，并在面板和DSI链路启用后再发送亮度命令。不要在NixOS profile中屏蔽`systemd-backlight@`或放弃亮度持久化。

关闭本任务需要满足：

- 将保存的亮度设置为非最大值后冷启动，恢复服务成功退出，不再返回`EINVAL`；
- 重启后恢复亮度，再次调节亮度仍能正常工作；
- 挂起并唤醒后，亮度状态和恢复服务均正常。

## 后置摄像头（`s5k3l6`）无法自动对焦

**状态**：未解决

**归属层**：上游用户态相机栈（`gaokun3/libcamera-gaokun`）及/或对焦马达驱动

前后摄像头在`libcamera-gaokun3`硬件ISP（`qcom-ife`）管线下的成像、自动曝光和白平衡均已实测正常，但后置摄像头`s5k3l6`目前无法自动对焦（行为与`gaokun3`组织上游`libcamera-gaokun`实现一致）。此外，内核日志仍会输出前摄时钟告警`hi846 2-0020: External clock freq should be 25000000, not 24000000.`（目前不影响成像，但建议在后续清理或确认）。

关闭本任务需要满足：

- 上游`gaokun3/libcamera-gaokun`（及必要的内核驱动）实现并合入`s5k3l6`自动对焦支持；
- 更新[pkgs/libcamera-gaokun3/default.nix](../pkgs/libcamera-gaokun3/default.nix)的固定提交；
- 在设备上实际对近景与远景合焦测试并确认自动对焦稳定工作。

## WCN6855电源序列修复待合入上游`gaokun3/linux`

**状态**：实机已验证，待上游合入与回切pin

**归属层**：`gaokun3/linux`中的PCIe电源管理与WCN6855电源序列

在7.4内核上，WCN6855曾出现进入s2idle后强制断电再重启导致`1c00000.pcie: Device not found`、ath11k无法枚举及蓝牙读取QCA版本超时的问题。根因已定位为7.4相对7.2.9的两处变化：

- `pwrseq-qcom-wcn`探测时由`GPIOD_ASIS`改为`GPIOD_OUT_LOW`，在具有常开`VCC_WLAN_3R9`与独立PERST#的本机上错误拉低`WLAN_EN`；
- 7.4新增的`qcom_pcie_shutdown()`在保留WoWLAN供电时仍拆除链路并拉低PERST#。

当前[pkgs/linux-gaokun3/pins.nix](../pkgs/linux-gaokun3/pins.nix)已临时固定到`wcn-vdd-rail`验证分支提交，且Wi-Fi与蓝牙在设备上已验证正常。最终方案需正式合入上游`gaokun3/linux`，避免长期停留在个人测试分支。

关闭本任务需要满足：

- 修复正式合入[gaokun3/linux](https://github.com/gaokun3/linux)；
- 将[pkgs/linux-gaokun3/pins.nix](../pkgs/linux-gaokun3/pins.nix)的`owner`、`repo`、`rev`与`hash`切回`gaokun3/linux`的不可变提交；
- 在设备上复测冷启动、普通重启、挂起后恢复与挂起后重启，确认`1c00000.pcie`建链、ath11k固件加载与蓝牙`hci0`初始化均正常。
