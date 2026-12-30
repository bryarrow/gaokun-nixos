# 文档索引

本页汇总华为MateBook E Go 2023（`gaokun3` / SC8280XP）NixOS支持仓库的用户文档、开发者架构文档、软件包文档与开放任务。

## 用户文档

| 主题 | 中文 | English |
| --- | --- | --- |
| 项目总览与快速开始 | [README.md](../README.md) | [README_en.md](../README_en.md) |
| EL2 / KVM使用指南 | [el2_kvm_guide_zh.md](el2_kvm_guide_zh.md) | [el2_kvm_guide_en.md](el2_kvm_guide_en.md) |
| Gaokun3相关生态资源 | [awesome_gaokun3_zh.md](awesome_gaokun3_zh.md) | [awesome_gaokun3_en.md](awesome_gaokun3_en.md) |

## 开发者与维护文档

- [整体架构说明](dev/architecture.md)：跨包与子系统的分层边界、内核构建模型、overlay与硬件profile设计、安装镜像及CI检查矩阵。
- [EL2启动架构设计](dev/el2.md)：独立EL2 EFI应用`gaokun3-el2`的硬件不变量、PE32+短名节区接口与NixOS双模接入。
- [许可证与第三方来源说明](dev/licensing.md)：原创代码`GPL-2.0-only`范围、全部17个软件包的许可证矩阵、上游来源与公开二进制缓存合规边界。
- [开放任务与已知问题](TODO.md)：当前已确认且尚未解决的硬件与集成问题。
- [AGENTS.md](../AGENTS.md)：仓库目录约束、开发验证流程、文案规范与硬件安全边界。
- [LICENSE](../LICENSE)：本仓库原创代码使用的GNU General Public License v2.0全文。

## 软件包文档

各软件包目录内的`README.md`记录该包的用途、输入输出、固定提交更新方法与验证方式：

| 软件包 | 文档 |
| --- | --- |
| `linux-gaokun3` | [pkgs/linux-gaokun3/README.md](../pkgs/linux-gaokun3/README.md) |
| `linux-firmware-gaokun3` | [pkgs/linux-firmware-gaokun3/README.md](../pkgs/linux-firmware-gaokun3/README.md) |
| `audioreach-topology-gaokun3` | [pkgs/audioreach-topology-gaokun3/README.md](../pkgs/audioreach-topology-gaokun3/README.md) |
| `alsa-ucm-conf-gaokun3` | [pkgs/alsa-ucm-conf-gaokun3/README.md](../pkgs/alsa-ucm-conf-gaokun3/README.md) |
| `patch-nvm-bdaddr` | [pkgs/patch-nvm-bdaddr/README.md](../pkgs/patch-nvm-bdaddr/README.md) |
| `touchscreen-tuner` | [pkgs/touchscreen-tuner/README.md](../pkgs/touchscreen-tuner/README.md)（接口规范：[INTERFACE.md](../pkgs/touchscreen-tuner/INTERFACE.md)） |
| `libfprint-gaokun3` | [pkgs/libfprint-gaokun3/README.md](../pkgs/libfprint-gaokun3/README.md) |
| `libcamera-gaokun3` | [pkgs/libcamera-gaokun3/README.md](../pkgs/libcamera-gaokun3/README.md)（同时覆盖`pipewire-gaokun3`与`wireplumber-gaokun3`） |
| `hexagonrpc-gaokun3` | [pkgs/hexagonrpc-gaokun3/README.md](../pkgs/hexagonrpc-gaokun3/README.md) |
| `libssc-gaokun3` | [pkgs/libssc-gaokun3/README.md](../pkgs/libssc-gaokun3/README.md) |
| `iio-sensor-proxy-gaokun3` | [pkgs/iio-sensor-proxy-gaokun3/README.md](../pkgs/iio-sensor-proxy-gaokun3/README.md) |
| `tcblaunch-gaokun3` | [pkgs/tcblaunch-gaokun3/README.md](../pkgs/tcblaunch-gaokun3/README.md) |
| `gaokun3-el2` | [pkgs/gaokun3-el2/README.md](../pkgs/gaokun3-el2/README.md) |
| `installer-iso` | [pkgs/installer-iso/README.md](../pkgs/installer-iso/README.md) |
