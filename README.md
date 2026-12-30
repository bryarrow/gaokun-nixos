# Gaokun NixOS

适用于华为 MateBook E Go 2023（gaokun3）的 NixOS 支持

本仓库为华为 MateBook E Go 2023（代号 `gaokun3`，高通骁龙 8cx Gen 3 / SC8280XP）提供 NixOS 支持，包含内核、机型专用固件、设备工具和 ALSA UCM 配置，并提供符合 nixos-hardware 风格的 NixOS 硬件 profile 和安装镜像。

## 特性

- 提供 `gaokun3.nixosModules.gaokun3` NixOS 硬件 profile 。
- 提供 `gaokun3.nixosModules.gaokun3-el2` profile，可以以 EL2 启动 NixOS 获得硬件虚拟化支持。
- 内核基于 [gaokun3/linux](https://github.com/gaokun3/linux) 固定的桌面内核提交构建。
- 自带机型专用固件，包括 DSP 固件和板载声卡使用的音频 topology。
- 自带蓝牙 NVM patcher、触摸屏调参工具和 ALSA UCM 配置。
- 提供基于[gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun)的指纹识别支持与基于[gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)的摄像头用户态栈。
- 提供安装镜像，使用正确的内核、设备树和命令行启动设备。

## 快速开始

将此仓库加入 flake 输入并导入基础 profile：

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    gaokun3.url = "github:gaokun3/nixos-gaokun3";
  };

  outputs = { nixpkgs, gaokun3, ... }: {
    nixosConfigurations.ego = nixpkgs.lib.nixosSystem {
      system = "aarch64-linux";
      modules = [
        gaokun3.nixosModules.gaokun3
        # 你的其余 NixOS 模块
      ];
    };
  };
}
```

导入 `gaokun3.nixosModules.gaokun3` 后，内核、设备树、内核命令行、固件、initrd 模块和设备服务都会自动配置。

### 注意事项

- `linux-firmware-gaokun3`的厂商文件与EL2所需的`tcblaunch-gaokun3`（微软签名Secure Launch组件）均不可公开再分发，使用通用`unfree`分类，需要在用户侧明确允许（仅使用基础EL1 profile时无需允许`tcblaunch-gaokun3`）：
```nix
nixpkgs.config.allowUnfreePredicate = pkg:
  builtins.elem (lib.getName pkg) [
    "linux-firmware-gaokun3"
    "tcblaunch-gaokun3"
  ];
```
- profile 中可覆盖的设置使用 `lib.mkDefault`。例如需要更换内核时，可设置 `boot.kernelPackages`；需要调整固件时，可设置 `hardware.firmware`。
- 内核使用本 flake 中固定的 nixpkgs 构建。不要将 `gaokun3` 输入的 nixpkgs 设置为跟随系统 nixpkgs，除非你确实打算重新编译内核；否则会生成不同的 derivation，并无法命中二进制缓存。
- 如果你直接设置了 `nixpkgs.pkgs`，需要自行将 `gaokun3.overlays.default` 应用到该包集合中。

## 安装

安装镜像基于 NixOS 官方最小安装镜像，并替换为本机的内核、设备树和内核命令行。构建方式：

```bash
nix build github:gaokun3/nixos-gaokun3#installer-iso
sudo dd if=result/iso/nixos-gaokun3.iso of=/dev/sdX bs=4M status=progress conv=fsync
```

`dd` 会直接覆盖目标磁盘，不会再次询问。完整流程请参考 [NixOS 安装指南](https://nixos.org/manual/nixos/stable/#sec-installation-manual)。

## NixOS profiles

| Flake module | 说明 |
| --- | --- |
| `nixosModules.gaokun3` | 基础硬件 profile，提供正常启动所需的全部配置。 |
| `nixosModules.gaokun3-el2` | 在基础 profile 之上添加 EL2 启动项，已包含基础 profile，无需重复导入。 |
| `nixosModules.default` | 等同于 `nixosModules.gaokun3`。 |

### 覆盖默认值

profile 只为标准 NixOS 选项设置默认值。例如，要关闭本项目的二进制缓存：

```nix
nix.settings.extra-substituters = [];
nix.settings.extra-trusted-public-keys = [];
```

要替换内核或固件，直接配置标准选项即可：

```nix
boot.kernelPackages = pkgs.linuxPackages_gaokun3;
hardware.firmware = [ pkgs.linux-firmware-gaokun3 ];
```

## EL2

默认情况下 Linux 以 EL1 启动，QHEE 作为 EL2 hypervisor。要以 EL2 启动以使用kvm硬件虚拟化等功能，可以改为导入 `gaokun3.nixosModules.gaokun3-el2`：

```nix
modules = [
  gaokun3.nixosModules.gaokun3-el2
];
```

该 profile 提供独立的 EL2 EFI 应用，并与基础 profile 共用同一个 `linux-gaokun3` 内核。EL2 启动不依赖启动器的驱动加载功能，也不依赖 systemd-boot 的 `extraFiles`：启动器只需要启动这个 EFI 应用，应用自己完成 EL2 设备树确认、DSP 协处理器预加载、Secure Launch 切换与内核启动；使用 GRUB、Limine 等启动器时也可直接链式启动 `config.system.build.gaokun3El2Efi`。

EL2 路径尚未实测，仍属于实验性功能。详细配置与验证说明见 [docs/el2_kvm_guide_zh.md](docs/el2_kvm_guide_zh.md)（英文版见 [docs/el2_kvm_guide_en.md](docs/el2_kvm_guide_en.md)）。

## 硬件支持

内核和 profile 提供以下支持：

- 显示、背光及竖屏旋转
- Himax HX83121A 触摸屏及触摸屏调参工具
- WSA8835 扬声器、WCD938x 编解码器及 ALSA UCM 配置
- WCN6855 Wi-Fi 和蓝牙，包括休眠前的 WoWLAN
- EC 电池、合盖状态、温度上报和 USB-C/UCSI
- NVMe 存储、USB 和 DisplayPort
- 前后摄像头的内核支持与`libcamera-gaokun3`硬件ISP（`qcom-ife`）用户态栈（尚未实测）
- Goodix GDIX5125 / FocalTech FTE7001指纹识别支持（`libfprint-gaokun3`，尚未实测）
- 高通 IRIS 视频编解码
- 可选的 EL2 启动

## 指纹识别与摄像头

### 指纹识别

`overlays.default`会在`aarch64-linux`上将`pkgs.libfprint`覆写为`libfprint-gaokun3`，以便标准`services.fprintd`使用`gaokun3_fpcmd`驱动。基础硬件profile默认不启用`fprintd`，也不改动PAM策略；启用后会自动注入所需的环境变量与设备访问权限：

```nix
services.fprintd.enable = true;
# 建议先关闭PAM集成，待设备上验证fprintd-enroll与fprintd-verify正常后再开启。
services.fprintd.enablePam = false;
```

指纹识别功能尚未实测。若内核升级导致`f100000.pinctrl`的`gpiochip`编号变化，可参考[pkgs/libfprint-gaokun3/README.md](pkgs/libfprint-gaokun3/README.md)覆盖`FP_GAOKUN3_GPIOCHIP`与`DeviceAllow`。

### 摄像头

基础硬件profile默认写入`/etc/libcamera/configuration.yaml`（优先选择`qcom-ife`硬件ISP管线，匹配不到时回退`simple`），并将`services.pipewire.package`和`services.pipewire.wireplumber.package`默认设置为链接`libcamera-gaokun3`的独立构建，在不影响桌面软件包二进制缓存的前提下支持PipeWire相机访问。

在用户配置中开启标准PipeWire即可接入：

```nix
services.pipewire.enable = true;
```

如需使用`cam`命令行工具（如`cam -l`），可将`pkgs.libcamera-gaokun3`加入`environment.systemPackages`。前后摄像头在`qcom-ife`硬件ISP下的成像、自动曝光、白平衡与对焦效果尚未实测，更多配置细节见[pkgs/libcamera-gaokun3/README.md](pkgs/libcamera-gaokun3/README.md)。

## 内核

内核使用 nixpkgs 的 `buildLinux` 构建，源码来自 [gaokun3/linux](https://github.com/gaokun3/linux) 的桌面内核代码树，后者负责 Linux 内核、设备树和板级配置。

本仓库不维护内核补丁队列。`pkgs/linux-gaokun3/pins.nix` 记录了不可变的 commit、源码版本、桌面发行版打包修订、`LOCALVERSION`以及源码 hash。内核包使用代码树中的 `gaokun3_defconfig`、nixpkgs 的通用内核配置，以及 `pkgs/linux-gaokun3/config/` 中经过审查的 gaokun3 配置片段。

## 软件包

| 软件包 | 说明 |
| --- | --- |
| `linux-gaokun3` | 基于固定 gaokun3 代码树构建的内核。 |
| `linuxPackages_gaokun3` | overlay 暴露的内核包集合。 |
| `linux-firmware-gaokun3` | 机型专用固件包。 |
| `alsa-ucm-conf-gaokun3` | 板载音频设备使用的 ALSA UCM2 配置。 |
| `patch-nvm-bdaddr` | 蓝牙 NVM patcher。 |
| `touchscreen-tuner` | 触摸屏调参工具。 |
| `libfprint-gaokun3` | 包含gaokun3指纹驱动（`gaokun3_fpcmd`）的`libfprint`构建。 |
| `libcamera-gaokun3` | 包含高通CAMSS/IFE（`qcom-ife`）硬件ISP管线的`libcamera`构建。 |
| `pipewire-gaokun3` | 链接`libcamera-gaokun3`的PipeWire构建。 |
| `wireplumber-gaokun3` | 链接`pipewire-gaokun3`的WirePlumber构建。 |
| `qebspil` | 从上游源码构建的 UEFI 驱动。 |
| `slbounce` | 从上游源码构建的 UEFI 应用。 |
| `tcblaunch-gaokun3` | 从 Microsoft Public Symbol Server 拉取的旧版微软签名 `tcblaunch.exe`（`unfree`）。 |
| `gaokun3-el2` | EL2 启动使用的独立 EFI 应用 stub 及组装工具（`gaokun3-el2-wrap`）。 |
| `gaokun3` | 默认入口包；`nix build` 不带包名时使用。 |
| `installer-iso` | 适用于 `aarch64-linux` 的安装镜像。 |

flake 还暴露 `overlays.default`、`nixosModules.gaokun3`、`nixosModules.gaokun3-el2`、`devShells` 和 `formatter`，以及 `nix flake check` 运行的各项检查。

## 仓库结构

```text
.
├── flake.nix              # 项目入口：定义 inputs、packages、overlays、
│                          # nixosModules、devShells、formatter、checks 和 installer-iso；只负责编排
├── flake.lock
├── README.md              # 用户入口：快速开始、profile 用法、硬件支持、安装与文档链接
├── LICENSE                # 本仓库原创代码的许可证（主体尚未最终确定）
├── pkgs/                  # 内核、固件、工具等的nix包
│   ├── linux-gaokun3/     # 内核包
│   ├── linux-firmware-gaokun3/  # 机型专用固件
│   ├── alsa-ucm-conf-gaokun3/   # 板载音频设备的 UCM2 配置
│   ├── patch-nvm-bdaddr/       # 蓝牙 NVM patcher
│   ├── touchscreen-tuner/      # 触摸屏调参工具
│   ├── libfprint-gaokun3/      # gaokun3指纹识别库（libfprint）
│   ├── libcamera-gaokun3/      # 高通CAMSS/IFE（qcom-ife）摄像头库（libcamera）
│   ├── pipewire-gaokun3/       # 链接libcamera-gaokun3的PipeWire构建
│   ├── wireplumber-gaokun3/    # 链接pipewire-gaokun3的WirePlumber构建
│   ├── qebspil/                # 从上游源码构建的 UEFI 驱动
│   ├── slbounce/               # 从上游源码构建的 UEFI 应用
│   ├── tcblaunch-gaokun3/      # 微软签名旧版 tcblaunch.exe（unfree）
│   ├── gaokun3-el2/            # EL2 独立 EFI 应用及其构建逻辑
│   └── gaokun3/                # 默认入口包（stub）
├── modules/               # NixOS 模块
│   ├── gaokun3.nix        # 基础硬件 profile：内核、设备树、命令行、固件、服务
│   ├── gaokun3-el2.nix    # 导入基础 profile，并添加 EL2 独立 EFI 应用
│   └── installer.nix      # 安装镜像专用模块
├── overlays/
│   └── default.nix        # 把本仓库的包注入用户的 nixpkgs 包集合
├── checks/
│   └── default.nix        # eval、overlay、NixOS profile 和包构建检查
├── docs/
│   ├── README.md          # 文档索引
│   ├── TODO.md            # 开放任务
│   ├── dev/               # 开发者架构文档：内核、profile、EL2、工具来源、许可证
│   └── ...                # 用户文档：安装指南、FAQ、已知限制、发布说明
└── .github/workflows/     # CI：评估、构建检查、缓存
```

## 开发

```bash
nix flake check --no-build   # 仅评估
nix flake check             # 构建检查项
nix develop                 # 进入默认开发环境
nix fmt                     # 格式化 Nix 文件
nix build .#linux-gaokun3
```

`nix flake check` 在 `aarch64-linux` 上评估 flake 接口、overlay 和 NixOS profile，并构建项目提供的全部包；在 `x86_64-linux` 上只运行评估检查与宿主单元测试，不构建 aarch64 产物。当前检查项包括 `eval`、`overlay`、`module-gaokun3`、`module-fprintd`、`module-overrides`、`module-gaokun3-el2`、`module-installer`、`gaokun3-el2-host-tests`、`documentation-links` 以及 aarch64 专用的 `gaokun3-el2`、`initrd-modules`、`installer-wiring`、`libfprint-gaokun3`、`libcamera-gaokun3`、`touchscreen-tuner` 和 `package-builds`。

Linux 内核、设备树和板级配置改动属于 [gaokun3/linux](https://github.com/gaokun3/linux)。Nix 打包、模块行为和发行版集成相关问题在本仓库处理。

## 文档

- [EL2 说明（中文）](docs/el2_kvm_guide_zh.md) / [EL2 Guide (English)](docs/el2_kvm_guide_en.md)
- [EL2 开发者架构说明](docs/dev/el2.md)
- [gaokun3/linux](https://github.com/gaokun3/linux)

## 许可证
