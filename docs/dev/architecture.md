# 仓库整体架构说明

本文说明`gaokun-nixos`跨包与跨子系统的架构边界、NixOS硬件profile分层设计、关键硬件子系统接线以及自动化检查机制。EL2独立EFI应用的专项设计见[el2.md](el2.md)，许可证与专有文件边界见[licensing.md](licensing.md)。

## 1. 仓库分层与职责边界

本仓库只负责Nix打包、NixOS硬件profile、overlay、安装镜像与文档，不承载内核补丁队列或厂商固件二进制副本：

- **内核与设备树层（[gaokun3/linux](https://github.com/gaokun3/linux)）**：维护SC8280XP / `gaokun3`桌面内核、设备树和`gaokun3_defconfig`。本仓库仅在[pkgs/linux-gaokun3/pins.nix](../../pkgs/linux-gaokun3/pins.nix)固定不可变commit和源码哈希。
- **第三方用户态与UEFI组件层**：`libfprint-gaokun`、`libcamera-gaokun`、`hexagonrpc`、`libssc`、`iio-sensor-proxy`、`audioreach-topology`、`alsa-ucm-conf`以及`gaokun3-el2`使用的上游UEFI/PIL源码均固定不可变上游提交或发布标签，并在Nix沙箱中从源码构建或按哈希校验获取。
- **本仓库自有集成层**：包含[modules/](../../modules/)、[overlays/default.nix](../../overlays/default.nix)、[checks/default.nix](../../checks/default.nix)以及自有工具`patch-nvm-bdaddr`、`touchscreen-tuner`与`gaokun3-el2`独立应用外壳。

## 2. 内核打包与配置增量

[pkgs/linux-gaokun3/default.nix](../../pkgs/linux-gaokun3/default.nix)通过nixpkgs的`buildLinux`构建`linux-gaokun3`：

- `defconfig = "gaokun3_defconfig"`与`enableCommonConfig = true`组合上游板级配置与NixOS发行版通用内核配置；
- [pkgs/linux-gaokun3/config/default.nix](../../pkgs/linux-gaokun3/config/default.nix)仅保存经过审查的NixOS侧增量：
  - 将`LOCALVERSION`固定为`pins.localVersion`，保证`modDirVersion`与内核模块目录一致；
  - 将`BT_HCIUART`固定为模块（`m`），确保`modules/gaokun3.nix`能在蓝牙NVM逐机生成完成后再显式加载`hci_uart`；
  - 显式声明`NVME_AUTH=y`、`INTEGRITY=n`及在`gaokun3_defconfig`中不可达的通用配置符号（`unreachableOptions`），避免Kconfig检查冲突。
- EL1与EL2完全共用同一个`linux-gaokun3`构建产物，不引入单独的`linux-gaokun3-el2`内核包。

## 3. Overlay与硬件Profile分层

### 3.1 `nixosModules`与`overlays/default.nix`

- [flake.nix](../../flake.nix)中的`nixosModules.gaokun3`是一个薄封装：同时导入[modules/gaokun3.nix](../../modules/gaokun3.nix)并注入`nixpkgs.overlays = [ self.overlays.default ]`；`modules/gaokun3.nix`自身不直接修改`nixpkgs.overlays`，便于直接设置`nixpkgs.pkgs`的用户按需复用。
- `nixosModules.gaokun3-el2`导入`nixosModules.gaokun3`与[modules/gaokun3-el2.nix](../../modules/gaokun3-el2.nix)，并通过`lib.mkOverride 900`覆盖基础profile中的`boot.kernelPackages`与`hardware.deviceTree.name`（优先级介于基础profile的`lib.mkDefault` `1000`与用户普通赋值`100`之间）。
- 遵循`nixos-hardware`范式：不定义`hardware.gaokun3.enable`等自定义开关，不设置`boot.loader.*`，也不替用户接受`unfree`许可。

### 3.2 二进制缓存隔离策略

[overlays/default.nix](../../overlays/default.nix)在`aarch64-linux`上对不同子系统采取了区分处理：

- **指纹栈**：仅`fprintd`直接依赖`libfprint`，因此overlay直接覆写`pkgs.libfprint = final.libfprint-gaokun3`，让标准`services.fprintd`与GDM无缝接入`gaokun3_fpcmd`驱动且不影响其他桌面软件包缓存。
- **摄像头栈**：全局覆写`pkgs.libcamera`或`pkgs.pipewire`会触发大量桌面软件重编并失去官方二进制缓存；因此overlay保留上游`pkgs.libcamera`与`pkgs.pipewire`不变，将`libcamera-gaokun3`、`pipewire-gaokun3`、`wireplumber-gaokun3`作为独立包暴露，再由[modules/gaokun3.nix](../../modules/gaokun3.nix)通过`services.pipewire.package`和`services.pipewire.wireplumber.package`默认接入。
- **SLPI传感器栈**：同样保留上游`pkgs.hexagonrpc`、`pkgs.libssc`与`pkgs.iio-sensor-proxy`不变，以独立包`hexagonrpc-gaokun3`、`libssc-gaokun3`与`iio-sensor-proxy-gaokun3`暴露，并由[modules/gaokun3.nix](../../modules/gaokun3.nix)通过标准选项`hardware.sensor.iio.package`默认接入。

## 4. 关键硬件子系统接线

[modules/gaokun3.nix](../../modules/gaokun3.nix)中面向实机硬件的关键设计约束包括：

- **内核命令行与启动参数**：固定包含`fw_devlink.sync_state=timeout`、`clk_ignore_unused`、`pd_ignore_unused`、`arm64.nopauth`、`efi=noruntime`、`efi_pstore.pstore_disable=1`、`fbcon=rotate:1`、`usbhid.quirks=0x12d1:0x10b8:0x21000000`、`himax_hx83121a_spi.disable_pressure=0`与`snd_usb_audio.index=-2,-2,-2,-2`。
- **initrd精简与WCN6855探测时序**：关闭通用`boot.initrd.includeDefaultModules`与`boot.initrd.systemd.tpm2.enable`以匹配精简内核；将`pwrseq-qcom-wcn`与`pci-pwrctrl-pwrseq`放入`boot.initrd.kernelModules`，并配置`softdep`，确保PCIe host controller在10秒`deferred_probe_timeout`窗口内为WCN6855上电。同时在设备树打包阶段通过`gaokun3-wcn6855-board-variant` overlay将`qcom,calibration-variant`修正为`NTM_TW220`。
- **蓝牙NVM逐机修补**：将`hci_uart`列入`boot.blacklistedKernelModules`，由`patch-nvm-bdaddr.service`依据DMI产品序列号派生唯一BDADDR并写入`/run/gaokun3/firmware/qca/`，再由`gaokun3-load-hci-uart.service`切换`firmware_class.path`后手动`modprobe hci_uart`；两个oneshot服务均设置`RemainAfterExit = true`与`restartIfChanged = false`，避免`nixos-rebuild switch`在运行中错误重跑。
- **音频与拓扑分离**：`hardware.firmware`将BSD-3-Clause许可的`audioreach-topology-gaokun3`与`unfree`的`linux-firmware-gaokun3`分离并置于`lib.mkBefore`；`ALSA_CONFIG_UCM2`指向`alsa-ucm-conf-gaokun3`。
- **指纹固件按需链接**：仅在用户开启`services.fprintd.enable`时，通过`systemd.tmpfiles.rules`将`/vendor/firmware/fingerpr.mbn`与`/vendor/firmware/gaokun3-goodix-cfg.bin`符号链接至未压缩的`linux-firmware-gaokun3`文件，并为`fprintd.service`注入`FP_GAOKUN3_FPCMD`与`DeviceAllow`。
- **SLPI/SSC传感器链路**：默认设置`hardware.sensor.iio.enable = lib.mkDefault true`与`hardware.sensor.iio.package = lib.mkDefault pkgs.iio-sensor-proxy-gaokun3`（最小安装镜像[modules/installer.nix](../../modules/installer.nix)中通过`lib.mkOverride 900 false`关闭）。启用时自动加载`fastrpc`模块、创建低权限`fastrpc`系统用户与udev权限规则，并启动`hexagonrpcd.service`以只读方式挂载`linux-firmware-gaokun3/share/gaokun3/hexagonrpcd-root`（含`RSCS.bin`与传感器注册表/JSON）；该服务设置`restartIfChanged = false`与`unitConfig.X-OnlyManualStart = true`，避免`nixos-rebuild switch`在运行中中断SLPI FastRPC隧道或首次切入时因节点权限未就绪退出失败。由于固定内核已启用`CONFIG_QCOM_PD_MAPPER=m`（内置`sc8280xp_domains`）与内核QRTR名称服务，无需再打包已废弃的用户态`pd-mapper`或`qrtr-ns`。

## 5. 安装镜像架构

[pkgs/installer-iso/default.nix](../../pkgs/installer-iso/default.nix)与[modules/installer.nix](../../modules/installer.nix)基于nixpkgs官方`installation-cd-minimal.nix`构建`nixos-gaokun3.iso`：

- 导入[modules/gaokun3.nix](../../modules/gaokun3.nix)，移除安装流程无关的重型/实验组件，关闭内核未提供的`zfs`/`cifs`支持；
- 使用`make-iso9660-image.nix`生成ISO9660镜像，并用自定义FAT EFI镜像（`system.build.gaokun3InstallerEsp`）替换官方GRUB EFI树，在其中放置`systemd-boot`与显式包含`linux`、`initrd`、`devicetree`和`options`的loader entry。

## 6. 自动化验证矩阵

[checks/default.nix](../../checks/default.nix)将验证分为跨平台评估/单测与`aarch64-linux`产物验证两层：

- **`x86_64-linux`与`aarch64-linux`共用检查**：`eval`、`overlay`、`module-gaokun3`、`module-fprintd`、`module-overrides`、`module-gaokun3-el2`、`module-installer`、`gaokun3-el2-host-tests`（ASan/UBSan C单元测试 + `test_wrap.py`）、`documentation-links`（`lychee --offline --include-fragments`）。
- **`aarch64-linux`专用构建检查**：`gaokun3-el2`（PE32+节区与EL2 DTB断言）、`initrd-modules`（`modprobe --show-depends`校验initrd模块）、`installer-wiring`（校验ISO内ESP的`loader/entries/nixos.conf`）、`libfprint-gaokun3`、`libcamera-gaokun3`、`sensors-stack`、`touchscreen-tuner`、`package-builds`（全量包构建）。
