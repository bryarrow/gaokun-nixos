# Gaokun NixOS

简体中文 | [English](README_en.md)

适用于华为MateBook E Go 2023（`gaokun3`）的NixOS支持。

本仓库为华为MateBook E Go 2023（代号`gaokun3`，高通骁龙8cx Gen 3 / SC8280XP）提供NixOS支持，包含桌面内核打包、机型专用固件、音频拓扑、ALSA UCM2配置、设备工具、指纹与摄像头用户态栈、EL2独立EFI应用，以及符合`nixos-hardware`风格的NixOS硬件profile与安装镜像。

## 特性

- 提供`gaokun3.nixosModules.gaokun3`基础硬件profile，默认以EL1启动。
- 提供`gaokun3.nixosModules.gaokun3-el2`硬件profile，可通过独立EFI应用以EL2启动NixOS以获得KVM硬件虚拟化支持（`systemd-boot`路径已实测可用）。
- 内核基于[gaokun3/linux](https://github.com/gaokun3/linux)固定的桌面内核提交构建。
- 提供机型专用固件（`linux-firmware-gaokun3`）与独立BSD-3-Clause许可的AudioReach音频拓扑（`audioreach-topology-gaokun3`）。
- 自带蓝牙NVM地址修补工具（`patch-nvm-bdaddr`）、Rust/GTK4触摸屏调参工具（`touchscreen-tuner`）与ALSA UCM2配置（`alsa-ucm-conf-gaokun3`）。
- 提供基于[gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun)的指纹识别支持、基于[gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)的高通CAMSS/IFE（`qcom-ife`）硬件ISP摄像头用户态栈，以及基于SLPI/SSC的环境光与方向感应传感器用户态栈（`hexagonrpc-gaokun3`、`libssc-gaokun3`、`iio-sensor-proxy-gaokun3`）。
- 提供基于`systemd-boot`的`aarch64-linux`安装镜像，以正确的内核、设备树和内核命令行启动设备。

## 快速开始

将本仓库加入flake输入并导入基础硬件profile：

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    gaokun3.url = "github:gaokun3/gaokun-nixos";
  };

  outputs =
    { nixpkgs, gaokun3, ... }:
    {
      nixosConfigurations.ego = nixpkgs.lib.nixosSystem {
        system = "aarch64-linux";
        modules = [
          gaokun3.nixosModules.gaokun3
          # 你的其余NixOS模块（包含启动器配置、文件系统等）
        ];
      };
    };
}
```

导入`gaokun3.nixosModules.gaokun3`后，内核、设备树、内核命令行、固件、initrd模块、音频UCM2、摄像头用户态栈、SLPI传感器栈和蓝牙NVM准备服务均会自动配置。硬件profile不选择也不配置启动器（`boot.loader.*`），启动器仍由用户配置决定。

### 注意事项

- `linux-firmware-gaokun3`（来自Windows Update的机型厂商固件）与EL2所需的`tcblaunch-gaokun3`（来自Microsoft Public Symbol Server的微软签名Secure Launch二进制）均不可公开再分发，使用通用`unfree`分类，需要在用户配置中显式允许（仅使用基础EL1 profile时无需允许`tcblaunch-gaokun3`）：

```nix
nixpkgs.config.allowUnfreePredicate =
  pkg:
  builtins.elem (lib.getName pkg) [
    "linux-firmware-gaokun3"
    "tcblaunch-gaokun3"
  ];
```

- 硬件profile中可覆盖的选项使用`lib.mkDefault`（EL2 profile对内核与设备树名称使用`lib.mkOverride 900`，仍低于用户普通赋值优先级`100`）。
- 内核使用本flake中锁定的`nixpkgs`构建。除非你打算在本地重新编译内核，否则不要将`gaokun3`输入的`nixpkgs`设置为`follows`系统`nixpkgs`。
- 如果你在配置中直接设置了`nixpkgs.pkgs`，需要自行将`gaokun3.overlays.default`应用到该包集合中。

## 安装

安装镜像基于NixOS官方最小安装镜像，替换为本机的内核、设备树、内核命令行与`systemd-boot` EFI镜像。构建并写入U盘方式：

```bash
nix build github:gaokun3/gaokun-nixos#installer-iso
sudo dd if=result/iso/nixos-gaokun3.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

`dd`会直接覆盖目标磁盘，不会再次询问。完整安装流程请参考[NixOS安装指南](https://nixos.org/manual/nixos/stable/#sec-installation-manual)。

## NixOS硬件profile

| Flake module | 说明 |
| --- | --- |
| `nixosModules.gaokun3` | 基础硬件profile，提供EL1正常启动与硬件运行所需的默认配置。 |
| `nixosModules.gaokun3-el2` | 在基础profile之上启用EL2独立EFI应用与EL2设备树；已包含基础profile，无需重复导入。 |
| `nixosModules.default` | 等同于`nixosModules.gaokun3`。 |

### 覆盖默认值

硬件profile只为标准NixOS选项设置默认值，不引入`hardware.gaokun3.enable`等自定义开关。需要替换内核、设备树、固件或摄像头栈时，直接覆盖标准选项即可：

```nix
boot.kernelPackages = pkgs.linuxPackages_gaokun3;
hardware.deviceTree.name = "qcom/sc8280xp-huawei-gaokun3.dtb";
hardware.firmware = [
  pkgs.audioreach-topology-gaokun3
  pkgs.linux-firmware-gaokun3
];
services.pipewire.package = pkgs.pipewire;
hardware.sensor.iio.enable = false;
environment.etc."libcamera/configuration.yaml".text = ''
  version: 1
'';
```

## EL2

默认情况下Linux以EL1启动，由高通QHEE担任EL2 hypervisor。若需要以EL2启动以启用KVM硬件虚拟化等功能，可导入`gaokun3.nixosModules.gaokun3-el2`（推荐通过NixOS的`specialisation`与EL1启动项共存）：

```nix
modules = [
  gaokun3.nixosModules.gaokun3-el2
];
```

该profile提供独立的EL2 EFI应用（`gaokun3-el2`），并与基础profile共用同一个`linux-gaokun3`内核。EL2启动不依赖启动器的全局UEFI驱动加载功能，也不依赖`boot.loader.systemd-boot.extraFiles`：启动器只需启动该EFI应用，应用自行完成EL2设备树确认、DSP协处理器预加载、Secure Launch切换与内核启动；使用GRUB、Limine等启动器时可直接链式启动`config.system.build.gaokun3El2Efi`。

`gaokun3-el2`在`systemd-boot`下的包装`Image`路径已在华为MateBook E Go 2023实机验证通过（KVM VHE硬件虚拟化、SMMUv3/v2、ADSP/CDSP/SLPI协处理器接管、物理扬声器与内置麦克风、GPU与Iris硬编解码、指纹识别、摄像头枚举、WCN6855 Wi-Fi/蓝牙、EC/USB-C/输入设备以及`s2idle`休眠唤醒均工作正常）；GRUB、Limine等启动器使用的单文件`gaokun3El2Efi`链式启动路径尚未单独实测。仍建议通过`specialisation`保留EL1启动项以便回退。详细配置、实测记录与已知日志说明见[docs/el2_kvm_guide_zh.md](docs/el2_kvm_guide_zh.md)（英文版见[docs/el2_kvm_guide_en.md](docs/el2_kvm_guide_en.md)）。

## 硬件支持

当前EL1路径各项核心硬件功能均已完成实机验证：

- 显示、背光及竖屏旋转（冷启动背光恢复服务的已知问题见[docs/TODO.md](docs/TODO.md)）
- Himax HX83121A触摸屏及GTK4触摸屏调参工具（`touchscreen-tuner`）
- WSA8835扬声器、WCD938x编解码器、AudioReach音频拓扑及ALSA UCM2配置
- WCN6855 Wi-Fi与蓝牙（含休眠前WoWLAN与逐机蓝牙NVM地址修补）
- EC电池、合盖状态、温度上报与USB-C/UCSI
- NVMe存储、USB与DisplayPort输出
- 前后摄像头成像与`libcamera-gaokun3`硬件ISP（`qcom-ife`）用户态栈（后置摄像头`s5k3l6`当前无法自动对焦，与上游`gaokun3/libcamera-gaokun`一致）
- Goodix GDIX5125 / FocalTech FTE7001指纹识别（`libfprint-gaokun3`）
- 高通IRIS硬件视频编解码
- 基于SLPI/SSC的环境光传感器（TCS3701，自动亮度）与加速度计（SH3001，方向感应）用户态栈集成（`hexagonrpc-gaokun3`、`libssc-gaokun3`、`iio-sensor-proxy-gaokun3`，尚未上机实测）
- 可选的EL2启动（`nixosModules.gaokun3-el2`，`systemd-boot`路径已实测支持KVM VHE硬件虚拟化、DSP预加载、音频、GPU/Iris硬编解码、指纹、Wi-Fi/蓝牙与`s2idle`休眠唤醒）

已知未解决的问题（包括EL1 stage-2启动窗口偶发硬复位重启、背光恢复服务冷启动失败与后摄自动对焦）统一记录在[docs/TODO.md](docs/TODO.md)。

## 指纹识别与摄像头

### 指纹识别

`overlays.default`会在`aarch64-linux`上将`pkgs.libfprint`覆写为`libfprint-gaokun3`，使标准`services.fprintd`与GDM直接使用`gaokun3_fpcmd`驱动。基础硬件profile默认不启用`fprintd`，也不改动PAM策略；启用后会自动通过`systemd.tmpfiles.rules`将`/vendor/firmware/fingerpr.mbn`与`/vendor/firmware/gaokun3-goodix-cfg.bin`链接到固件包，并为`fprintd.service`注入所需环境变量与设备访问权限：

```nix
services.fprintd.enable = true;
# 如需先用fprintd-enroll与fprintd-verify确认效果，可先关闭PAM集成。
services.fprintd.enablePam = false;
```

若内核升级导致`f100000.pinctrl`的`gpiochip`编号变化，可参考[pkgs/libfprint-gaokun3/README.md](pkgs/libfprint-gaokun3/README.md)覆盖`FP_GAOKUN3_GPIOCHIP`与`DeviceAllow`。

### 摄像头

基础硬件profile默认写入`/etc/libcamera/configuration.yaml`（优先匹配`qcom-ife`硬件ISP管线，匹配不到时回退`simple`），并将`services.pipewire.package`和`services.pipewire.wireplumber.package`默认设置为链接`libcamera-gaokun3`的独立构建，在不影响桌面软件包二进制缓存的前提下支持PipeWire相机访问。

在用户配置中开启标准PipeWire即可接入：

```nix
services.pipewire.enable = true;
```

如需使用`cam`命令行工具（如`cam -l`），可将`pkgs.libcamera-gaokun3`加入`environment.systemPackages`。前后摄像头成像、自动曝光与白平衡均已正常；后置摄像头`s5k3l6`目前尚无法自动对焦（与上游`gaokun3/libcamera-gaokun`一致）。更多配置细节见[pkgs/libcamera-gaokun3/README.md](pkgs/libcamera-gaokun3/README.md)。

## 内核

内核使用nixpkgs的`buildLinux`构建，源码来自[gaokun3/linux](https://github.com/gaokun3/linux)的桌面内核代码树，后者负责Linux内核、设备树和板级配置。

本仓库不维护内核补丁队列。[pkgs/linux-gaokun3/pins.nix](pkgs/linux-gaokun3/pins.nix)记录了不可变的commit、源码版本、桌面发行版打包修订、`LOCALVERSION`以及源码哈希。内核包使用代码树中的`gaokun3_defconfig`、nixpkgs的通用内核配置，以及[pkgs/linux-gaokun3/config/default.nix](pkgs/linux-gaokun3/config/default.nix)中经过审查的gaokun3配置片段。

## 软件包

| 软件包 | 许可证 | 说明 |
| --- | --- | --- |
| `linux-gaokun3` | `GPL-2.0-only` | 基于固定gaokun3代码树构建的桌面内核。 |
| `linuxPackages_gaokun3` | `GPL-2.0-only` | overlay暴露的内核包集合。 |
| `linux-firmware-gaokun3` | `unfree` | 来自Windows Update的机型专用固件包（含DSP、SLPI传感器数据与指纹固件，不可公开再分发）。 |
| `audioreach-topology-gaokun3` | `BSD-3-Clause` | 来自`linux-firmware`的SC8280XP AudioReach音频拓扑（`LICENCE.linaro`）。 |
| `alsa-ucm-conf-gaokun3` | `BSD-3-Clause`、`GPL-2.0-only` | 板载音频设备使用的ALSA UCM2配置。 |
| `patch-nvm-bdaddr` | `GPL-2.0-only` | 逐机蓝牙NVM地址修补工具。 |
| `touchscreen-tuner` | `GPL-2.0-only` | 基于Rust与GTK4的Himax HX83121A触摸屏调参工具。 |
| `libfprint-gaokun3` | `LGPL-2.1-or-later` | 包含gaokun3指纹驱动（`gaokun3_fpcmd`）的`libfprint`构建。 |
| `libcamera-gaokun3` | `LGPL-2.1-or-later`、`GPL-2.0-or-later`、`Apache-2.0` | 包含高通CAMSS/IFE（`qcom-ife`）硬件ISP管线的`libcamera`构建。 |
| `pipewire-gaokun3` | `MIT` | 链接`libcamera-gaokun3`的PipeWire构建。 |
| `wireplumber-gaokun3` | `MIT` | 链接`pipewire-gaokun3`的WirePlumber构建。 |
| `hexagonrpc-gaokun3` | `GPL-3.0-only` | 附带SLPI路径CR剥离补丁的`hexagonrpc`构建。 |
| `libssc-gaokun3` | `GPL-3.0-only` | 附带TCS3701连续光感与SLPI就绪重试补丁的`libssc`构建。 |
| `iio-sensor-proxy-gaokun3` | `GPL-3.0` | 链接`libssc-gaokun3`并附带SSC加速度计udev规则的`iio-sensor-proxy`构建。 |
| `tcblaunch-gaokun3` | `unfree` | 从Microsoft Public Symbol Server拉取的旧版微软签名`tcblaunch.exe`（不可公开再分发）。 |
| `gaokun3-el2` | `GPL-2.0-only` | EL2启动使用的纯开源独立EFI应用stub及组装工具（`gaokun3-el2-wrap`）。 |
| `gaokun3` | `GPL-2.0-only` | 默认入口说明包；`nix build`不带包名时使用。 |
| `installer-iso` | 组合镜像 | 适用于`aarch64-linux`的NixOS安装镜像（输出`nixos-gaokun3.iso`）。 |

flake同时暴露`overlays.default`、`nixosModules.gaokun3`、`nixosModules.gaokun3-el2`、`nixosModules.default`、`devShells`、`formatter`以及`nix flake check`运行的各项检查。

## 仓库结构

```text
.
├── flake.nix                  # 项目入口：定义inputs、packages、overlays、nixosModules、devShells、formatter与checks
├── flake.lock
├── LICENSE                    # 本仓库原创代码的GPL-2.0-only许可证全文
├── README.md                  # 中文主入口文档
├── README_en.md               # 英文主入口文档
├── AGENTS.md                  # 仓库协作边界、工作流与语言规范
├── pkgs/                      # 内核、固件、工具与用户态栈的Nix包
│   ├── linux-gaokun3/         # 内核包（pins.nix与config/增量配置）
│   ├── linux-firmware-gaokun3/# 机型专用固件（Windows Update FE3固定输出）
│   ├── audioreach-topology-gaokun3/ # SC8280XP AudioReach音频拓扑（BSD-3-Clause）
│   ├── alsa-ucm-conf-gaokun3/ # 板载音频设备的ALSA UCM2配置
│   ├── patch-nvm-bdaddr/      # 逐机蓝牙NVM地址修补工具
│   ├── touchscreen-tuner/     # Rust/GTK4触摸屏调参工具与提权helper
│   ├── libfprint-gaokun3/     # gaokun3指纹识别库（libfprint）
│   ├── libcamera-gaokun3/     # 高通CAMSS/IFE（qcom-ife）摄像头库（libcamera）
│   ├── pipewire-gaokun3/      # 链接libcamera-gaokun3的PipeWire构建
│   ├── wireplumber-gaokun3/   # 链接pipewire-gaokun3的WirePlumber构建
│   ├── hexagonrpc-gaokun3/    # 附带CR剥离补丁的SLPI FastRPC文件服务
│   ├── libssc-gaokun3/        # 附带TCS3701/SLPI补丁的Qualcomm SSC库
│   ├── iio-sensor-proxy-gaokun3/ # 链接libssc-gaokun3的传感器D-Bus代理与udev规则
│   ├── tcblaunch-gaokun3/     # 微软签名旧版tcblaunch.exe（unfree）
│   ├── gaokun3-el2/           # EL2独立EFI应用stub、单元测试与组装工具
│   ├── installer-iso/         # aarch64-linux安装镜像构建入口
│   └── gaokun3/               # 默认入口说明包
├── modules/                   # NixOS模块
│   ├── gaokun3.nix            # 基础硬件profile：内核、设备树、命令行、固件、服务
│   ├── gaokun3-el2.nix        # 导入基础profile并包装独立EL2 EFI应用
│   └── installer.nix          # 安装镜像专用模块（systemd-boot ESP封装）
├── overlays/
│   └── default.nix            # 将本仓库的包与内核包集合注入用户的nixpkgs
├── checks/
│   └── default.nix            # eval、overlay、NixOS profile、单测、文档链接与包构建检查
└── docs/
    ├── README.md              # 文档总索引
    ├── TODO.md                # 开放任务与已知硬件问题
    ├── el2_kvm_guide_zh.md    # EL2 / KVM使用指南（中文）
    ├── el2_kvm_guide_en.md    # EL2 / KVM Guide（English）
    ├── awesome_gaokun3_zh.md  # Gaokun3相关资源清单（中文）
    ├── awesome_gaokun3_en.md  # Awesome Gaokun3（English）
    └── dev/                   # 开发者架构、EL2设计与许可证文档
        ├── architecture.md
        ├── el2.md
        └── licensing.md
```

## 开发

```bash
nix flake check --no-build   # 仅评估
nix flake check              # 运行检查项（aarch64-linux上会构建全部包）
nix develop                  # 进入默认开发环境
nix fmt                      # 格式化Nix文件
nix build .#linux-gaokun3
nix run nixpkgs#lychee -- --offline --include-fragments --no-progress .
```

`nix flake check`在`aarch64-linux`上评估flake接口、overlay和NixOS profile，并构建项目提供的全部包；在`x86_64-linux`上运行评估检查、EL2宿主单元测试和文档链接检查，不构建aarch64产物。当前检查项包括`eval`、`overlay`、`module-gaokun3`、`module-fprintd`、`module-overrides`、`module-gaokun3-el2`、`module-installer`、`gaokun3-el2-host-tests`、`documentation-links`，以及aarch64专用的`gaokun3-el2`、`initrd-modules`、`installer-wiring`、`libfprint-gaokun3`、`libcamera-gaokun3`、`sensors-stack`、`touchscreen-tuner`与`package-builds`。

Linux内核、设备树和板级配置改动属于[gaokun3/linux](https://github.com/gaokun3/linux)；Nix打包、模块行为与发行版集成相关问题在本仓库处理。

## 文档

- [文档总索引](docs/README.md)
- [EL2 / KVM使用指南（中文）](docs/el2_kvm_guide_zh.md) / [EL2 / KVM Guide (English)](docs/el2_kvm_guide_en.md)
- [Awesome Gaokun3（中文）](docs/awesome_gaokun3_zh.md) / [Awesome Gaokun3 (English)](docs/awesome_gaokun3_en.md)
- [整体架构说明](docs/dev/architecture.md) · [EL2架构设计](docs/dev/el2.md) · [许可证与第三方来源说明](docs/dev/licensing.md)
- [开放任务与已知问题](docs/TODO.md)

## 致谢

本项目的实现建立在众多上游项目与开源社区工作的基础之上，特此致谢：

- **`gaokun3`社区与上游仓库**：感谢[gaokun3/linux](https://github.com/gaokun3/linux)维护桌面Linux内核、设备树与板级支持，[gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun)与[gaokun3/fprintd-gaokun-config](https://github.com/gaokun3/fprintd-gaokun-config)提供Goodix/FocalTech指纹驱动与服务配置，[gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)与[gaokun3/libcamera-gaokun-config](https://github.com/gaokun3/libcamera-gaokun-config)提供高通CAMSS/IFE硬件ISP相机栈，以及[gaokun3/macos](https://github.com/gaokun3/macos)在华为BIOS 2.15/9.01上对EL2 Secure Launch与ADSP预加载安全不变量的探索与参考实现。
- **高通ARM64 EL2 / UEFI生态**：感谢[TravMurav/slbounce](https://github.com/TravMurav/slbounce)提供Qualcomm Secure Launch开源实现，[stephan-gh/qebspil](https://github.com/stephan-gh/qebspil)提供`ExitBootServices()`前远程处理器PIL加载实现，以及[ncroxon/gnu-efi](https://github.com/ncroxon/gnu-efi)与[dgibson/dtc](https://github.com/dgibson/dtc)（`libfdt`）提供底层UEFI头文件与设备树解析支持。
- **早期MateBook E Go Linux社区与固件获取工具**：感谢[whitelewi1-ctrl/matebook-e-go-linux](https://github.com/whitelewi1-ctrl/matebook-e-go-linux)提供SC8280XP ALSA UCM2机型入口配置与早期Linux适配工作；感谢Gustave Monce及贡献者维护的[matebook-e-go/UUPMediaCreator](https://github.com/matebook-e-go/UUPMediaCreator)，本仓库`fetch-uup.py`的Windows Update FE3 SOAP请求结构参考并移植自该项目。
- **上游内核、固件与发行版社区**：感谢Linux内核ARM64 / Qualcomm（`linux-arm-msm`）与ThinkPad X13s（SC8280XP）主线贡献者奠定的SC8280XP平台支持基础，感谢Linaro与[`linux-firmware`](https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git)提供可再分发的SC8280XP AudioReach音频拓扑与WCN6855固件，并感谢[NixOS / Nixpkgs](https://github.com/NixOS/nixpkgs)社区提供`buildLinux`、`nixos-hardware`范式及完整的用户态打包基础。

## 许可证

本仓库的原创代码（包括Nix表达式、NixOS硬件profile、overlay、检查项、`patch-nvm-bdaddr`、`touchscreen-tuner`以及本仓库自有脚本与文档）采用 **GNU General Public License v2.0 only（`GPL-2.0-only`）** 发布，许可证全文见根目录[LICENSE](LICENSE)。

本仓库涉及的第三方开源代码与专有二进制文件各自保留其原有版权与许可条款，不受仓库整体许可证覆盖：

- 第三方开源组件（如`linux-gaokun3`、`audioreach-topology-gaokun3`、`alsa-ucm-conf-gaokun3`、`libfprint-gaokun3`、`libcamera-gaokun3`、`hexagonrpc-gaokun3`、`libssc-gaokun3`、`iio-sensor-proxy-gaokun3`、`gaokun3-el2`及`fetch-uup.py`引用的`UUPMediaCreator`）遵循各自上游许可证并随包或同目录保留许可文本；
- 专有固件与签名组件（`linux-firmware-gaokun3`与`tcblaunch-gaokun3`）标记为`unfree`，仅允许用户在本地显式启用和构建，禁止公开再分发或上传至公开二进制缓存。

各软件包的完整许可证边界与来源清单详见[docs/dev/licensing.md](docs/dev/licensing.md)。
