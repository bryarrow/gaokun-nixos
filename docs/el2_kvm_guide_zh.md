# 华为MateBook E Go 2023 EL2 / KVM使用指南

> **状态**：已实测可用——独立的`gaokun3-el2` EFI应用与`nixosModules.gaokun3-el2`在`systemd-boot`（包装`Image`）路径下已在华为MateBook E Go 2023实机验证通过（KVM VHE硬件虚拟化、SMMUv3/v2、ADSP/CDSP/SLPI预加载、物理扬声器与麦克风、GPU/显示、Iris硬编解码、指纹识别、摄像头枚举、WCN6855 Wi-Fi/蓝牙、EC/Type-C/输入与`s2idle`休眠唤醒均正常）。GRUB/Limine使用的单文件`gaokun3El2Efi`链式启动路径尚未单独实测；仍建议通过`specialisation`保留可回退的EL1启动项。

## 1. 概述

默认情况下，华为MateBook E Go 2023（`gaokun3` / SC8280XP）上的NixOS在EL1异常级别启动，由高通QHEE充当EL2 hypervisor。导入`gaokun3.nixosModules.gaokun3-el2`后，系统可通过EL2启动，从而启用Linux KVM硬件虚拟化，同时保持ADSP、CDSP（NSP0）与SLPI协处理器正常工作。

本仓库EL2实现的核心特性：

- **共用同一内核**：EL1与EL2共用同一个`linux-gaokun3`内核包，不再单独构建`linux-gaokun3-el2`内核。
- **独立EFI应用**：`gaokun3-el2`将Qualcomm Secure Launch（EL1→EL2）与远程处理器DSP预加载整合进单一的独立ARM64 EFI应用，不向`\EFI\systemd\drivers\`安装全局UEFI驱动，也不依赖`boot.loader.systemd-boot.extraFiles`。
- **默认零手工ESP文件**：EL2硬件profile在组装阶段自动内嵌`tcblaunch.exe`（由`tcblaunch-gaokun3`直接从Microsoft Public Symbol Server拉取）和3个DSP固件（来自`linux-firmware-gaokun3`的`qcadsp8280.mbn`、`qccdsp8280.mbn`、`qcslpi8280.mbn`），同时仍保留启动期从ESP覆盖的能力。

## 2. 推荐NixOS配置

建议保持EL1为默认启动项，并通过NixOS的`specialisation`增加独立的EL2启动项，以便随时从启动器菜单安全回退：

```nix
{ lib, ... }:
{
  imports = [
    gaokun3.nixosModules.gaokun3
  ];

  # linux-firmware-gaokun3（UUP机型固件）与tcblaunch-gaokun3（微软签名
  # Secure Launch二进制）均为unfree，需由用户在配置中显式允许。
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "linux-firmware-gaokun3"
      "tcblaunch-gaokun3"
    ];

  specialisation.el2.configuration = {
    system.nixos.tags = [ "el2" ];
    imports = [
      gaokun3.nixosModules.gaokun3-el2
    ];
  };
}
```

如果希望直接将EL2设为默认配置，可直接导入`gaokun3.nixosModules.gaokun3-el2`（该模块已包含基础硬件profile，无需重复导入`gaokun3`）。

## 3. 启动器用法

EL2硬件profile不设置任何`boot.loader.*`选项，启动器选择完全由用户配置决定。

### `systemd-boot`（推荐）

无需额外配置启动器。`modules/gaokun3-el2.nix`会将`linux-gaokun3`的`Image`包装在`gaokun3-el2`独立EFI应用内，并将`hardware.deviceTree.name`设为`qcom/sc8280xp-huawei-gaokun3-el2.dtb`。`systemd-boot`通过UEFI `LoadImage`/`StartImage`直接启动该应用，原生支持多代回滚与内核命令行编辑。

### GRUB、Limine、rEFInd或UEFI固件直启

在ARM64平台上，GRUB的`linux`命令与Limine的`protocol: linux`默认直接解析Linux内核镜像头而不走UEFI PE入口，会绕过EL2启动链。使用这类启动器时，请使用`config.system.build.gaokun3El2Efi`生成的完整单文件独立EFI应用（已内嵌`.linux`、`.initrd`、`.dtb`、`.cmdline`、`.tcb`与DSP固件），通过GRUB的`chainloader`或Limine的`protocol: efi_chainload`直接启动。

## 4. 启动期ESP覆盖与排障回退

虽然`tcblaunch.exe`与DSP固件默认已内嵌，但`gaokun3-el2`在启动时仍优先检查ESP上的外部文件，方便不重新构建即进行实机排障：

- **`tcblaunch.exe`覆盖查找顺序**（跨FAT卷扫描）：
  1. 与当前EFI镜像同目录下的`tcblaunch.exe`
  2. `\EFI\gaokun3\tcblaunch.exe`
  3. `\tcblaunch.exe`
  4. 内置`.tcb`节区（默认回退）
- **DSP固件覆盖路径**：
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qcadsp8280.mbn`
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qccdsp8280.mbn`
  - `\firmware\qcom\sc8280xp\HUAWEI\gaokun3\qcslpi8280.mbn`
  - 未找到对应外部文件时，自动使用内置`.qadsp`/`.qcdsp`/`.qslpi`节区。

如果`tcblaunch.exe`校验失败、QHEE拒绝Secure Launch或检测到当前设备树并非EL2设备树，`gaokun3-el2`会在屏幕上输出诊断信息，完整撤销UEFI挂钩并释放资源，稍作停顿后安全返回启动器菜单。

## 5. 上机验证

在设备上冷启动进入EL2启动项后，运行以下命令核查状态：

```sh
dmesg | grep -Ei 'kvm|hyp mode|el2|q6v5|adsp|cdsp|slpi|remoteproc|pcie_smmu'
ls -l /dev/kvm
cat /sys/class/remoteproc/remoteproc*/{name,state}
```

重点确认：

- 内核日志显示`CPU: All CPU(s) started at EL2`与`kvm [1]: VHE mode initialized successfully`，且`/dev/kvm`可创建ARM64 VM并执行Guest EL1代码；
- `adsp`、`cdsp`（`nsp0`）与`slpi`远程处理器均成功接管并处于`attached`状态，FastRPC与GPR服务正常注册；
- `14f80000.iommu`（SMMUv3）与`15000000.iommu`（SMMUv2）上线，NVMe与WCN6855正确接入IOMMU；
- 物理扬声器与内置麦克风、GPU与Iris硬编解码、指纹识别、摄像头枚举、WCN6855 Wi-Fi/蓝牙、EC/USB-C及`s2idle`休眠唤醒工作正常。

## 6. 已知限制与预期日志

- 在无QHEE的EL2模式下，ADSP/CDSP/SLPI由`ExitBootServices()`前预启动并由Linux以只读方式接管（`qcom,broken-reset`，状态为`attached`）。如果DSP在运行期发生致命崩溃，无法热重启，必须完整重启设备。
- EL2模式下`dmesg`中以下日志属于平台/固件特性导致的常规回退或非阻塞提示，不影响对应功能工作：
  - `arch_timer: [Firmware Bug]: VHE-capable CPU without EL2 virtual timer interrupt`与`psci: [Firmware Bug]: failed to set PC mode: -3`：内核自动回退至`hyp-phys`与OSI模式，KVM VHE不受影响；
  - `msm`显示`Zap shader not enabled - using SECVID_TRUST_CNTL instead`：EL2设备树关闭`zap-shader`后的正常初始化路径；
  - `qcom_q6v5_pas ... failed to get shutdown_state: -22`：SLPI/CDSP在attach阶段的常规提示，随后两者正常进入`attached`状态；
  - 开机阶段偶发单次`qcom-apm gprsvc` opcode超时或运行期偶发`[dpu error]vblank timeout: 400000`，目前未观察到功能阻塞。
- `tcblaunch-gaokun3`与`linux-firmware-gaokun3`均为专有`unfree`文件，禁止将它们或包含它们的衍生构建结果上传至公开二进制缓存。
- 英文版指南见：[docs/el2_kvm_guide_en.md](el2_kvm_guide_en.md)。
