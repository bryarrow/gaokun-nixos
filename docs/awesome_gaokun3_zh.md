# Awesome Gaokun3

简体中文 | [English](awesome_gaokun3_en.md)

面向华为MateBook E Go 2023（`gaokun3`）的精选社区与生态资源列表。

## Waydroid

[Waydroid](https://waydroid.org/)：基于容器在Linux上运行Android的方案，支持硬件加速并与宿主系统集成。配合最新内核与固件，Waydroid可在Gaokun3上顺畅运行Android应用。

[dragon-waydroid](https://github.com/dragon-waydroid)是基于上游[Waydroid-ATV](https://github.com/Waydroid-ATV)的定制构建，为Gaokun3等高通主线设备加入了`v4l2m2m`硬件解码支持，并提供LineageOS 23.2（Android 16 QPR2）镜像。

### 独立Waydroid会话

[Setting up Waydroid only Sessions](https://docs.waydro.id/faq/setting-up-waydroid-only-sessions)：配置独立Waydroid会话的参考指南。配置前需确保系统已安装相应的窗口管理器（例如在NixOS中安装`mutter`或参考对应桌面环境配置）。

## MPV

可参考[Radxa Q6A文档](https://docs.radxa.com/en/dragon/q6a/system-config/mpv)配置MPV硬件视频解码加速，相关参数同样适用于Gaokun3。
