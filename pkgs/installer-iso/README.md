# installer-iso

`installer-iso` 构建适用于 Huawei MateBook E Go 2023 的 NixOS 安装镜像。

## 输入

- flake 固定的 `nixpkgs` 输入及其官方最小安装镜像模块；
- 本仓库的基础硬件 profile `modules/gaokun3.nix`；
- 本仓库的 `gaokun3` 内核、机型和音频固件以及相关运行时包。

安装镜像只安装安装流程所需的组件，因此不导入 EL2 profile，也不包含触摸屏调参工具。硬件 profile 仍会启用触摸屏驱动。

## 输出与启动方式

构建结果位于 `result/iso/nixos-gaokun3.iso`。镜像直接使用 Nixpkgs 官方的 `make-iso9660-image.nix`：整盘是卷标为 `nixos-gaokun3-27.05-aarch64` 的 ISO9660，并嵌入一个 FAT EFI 启动镜像。EFI 镜像内的 `EFI/BOOT/BOOTAA64.EFI` 是 systemd-boot。

systemd-boot 的 loader entry 同时指定内核、initrd 和 `qcom/sc8280xp-huawei-gaokun3.dtb`，通过 `devicetree` 指令把设备树交给内核；kernel 命令行包含本机启动所需的 QCOM、PCIe、USB、显示旋转和 `efi=noruntime` 参数。镜像不使用 GRUB，也不提供 EL2 启动项。

## 验证

评估安装镜像及其检查：

```sh
nix flake check --no-build
```

构建安装镜像：

```sh
nix build .#installer-iso
```

构建成功用于确认镜像生成与引导配置完整；安装镜像在华为MateBook E Go 2023设备上的
引导、显示、存储与安装流程已实测正常。
