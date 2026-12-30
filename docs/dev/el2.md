# EL2启动架构设计

本文说明本仓库在华为MateBook E Go 2023（`gaokun3` / SC8280XP）上的EL2启动设计、从[`gaokun3/macos`](https://github.com/gaokun3/macos)吸收的实机安全不变量、NixOS双模接入方式以及许可证边界。

## 1. 为什么采用独立EFI应用而不是全局UEFI驱动

在传统SC8280XP Linux EL2方案中，`slbounceaa64.efi`与`qebspilaa64.efi`常作为全局驱动部署到`\EFI\systemd\drivers\`，并由用户在ESP中手工维护`\tcblaunch.exe`与`\firmware\...`。这种模式在NixOS上存在以下问题：

1. **绑定特定启动器**：强依赖`systemd-boot`的驱动自动加载机制与`boot.loader.systemd-boot.extraFiles`，与本仓库“profile不选择也不配置启动器”的约束冲突；
2. **全局副作用**：常驻驱动挂接了整个UEFI会话的`ExitBootServices()`，多系统引导（EL1 NixOS、Windows 11）需要额外的启发式FDT检测或NVRAM变量旁路；
3. **ESP状态易漂移**：手工维护的`/firmware/`与`/tcblaunch.exe`无法随NixOS代（generation）原子回滚。

本仓库将Secure Launch与协处理器预加载整合进单一的独立ARM64 PE32+ `EFI_APPLICATION`（`pkgs/gaokun3-el2`）。该应用在单次Linux启动尝试的生命周期内完成全部EL2准备并链式启动内核；若任何一步失败返回，完整撤销`gBS`挂钩、恢复CRC32并释放资源，不污染其他启动项。

## 2. 从`gaokun3/macos`吸收的关键硬件不变量

调研`gaokun3/macos`（`rework`分支）的`efi/slbounce/`（BSD-3-Clause）与`efi/adsp/`（GPL-2.0-only）后，本仓库在`pkgs/gaokun3-el2`中保留并适配了以下全部实机不变量：

- **零`gnu-efi`/EDK2静态库依赖**：直接使用`clang --target=aarch64-unknown-windows`与`lld-link`构建，代码精简可审计；
- **OEM BIOS兼容（含华为BIOS 2.15与9.01）**：不过滤`SystemTable->FirmwareVendor`，直接通过`SL_CMD_IS_AVAILABLE`权威探测QHEE；修改`gBS`函数表后严格重新计算`gBS->Hdr.CRC32`，失败即回滚；
- **PE32+边界校验（`sl_image.h`）**：在分配与展开2 MiB `EfiLoaderData`前校验`tcblaunch.exe`的头、节区VA/Raw互不重叠、以及8字节对齐的Authenticode `WIN_CERTIFICATE`记录；
- **`EfiRuntimeServicesCode`常驻跳板与`VBAR_EL2`保护**：虽然本应用本身是`EFI_APPLICATION`（由固件加载至`EfiLoaderCode`），运行期会专门分配2页（8 KiB）`EfiRuntimeServicesCode`拷贝位置无关的`.text.Sl`（含`sl_el2_entry`、`sl_longjmp_el2`与2 KiB对齐`sl_el2_park_vectors`），并执行D-Cache清理与I-Cache失效，保证`tb_virt == tb_phys`且退出BootServices后`VBAR_EL2`与`TPIDR_EL2`永不指向已回收内存；
- **内存图快照与防Stage-2 Data Abort（`sl_map.h`）**：在`GetMemoryMap`时向预分配缓冲区快照原始固件描述符并校验`MapKey`；在调用原始`ExitBootServices`前清理有效区域（跳过`EFI_MEMORY_RP`）；在`SL_CMD_PREPARE`之后**严禁读写或刷写`tz_data`与`tcb_buf`**（QHEE已将其从HLOS Stage-2页表移除），仅精准清理活跃栈帧（`sl_live_stack`含FP/LR）与`g_sl_jmp_buf`；切入EL2 VHE后保持`DAIFSet #0xf`全屏蔽中断；
- **SC8280XP保留内存校验（`pil_map.h`）**：复用`stephan-gh/qebspil@8e4d9e67`的SCM/PIL核心流程，但在准备`ADSP`（`0x86c00000+0x2000000`）、`SLPI`（`0x88c00000+0x1500000`）、`NSP0`（`0x8a100000+0x1e00000`）前通过`gk_region_reserved()`严格验证UEFI MemoryMap中对应区间完全由无重叠、非runtime的`EfiReservedMemoryType`覆盖；
- **规避上游`qebspil` 500秒`Stall`缺陷**：late `ExitBootServices()`回调直接返回`pil_finish_all()`，不再调用上游条件反写的`BS->Stall(500 * 1000 * 1000)`。

## 3. 共用内核与PE32+短名节区设计

本仓库固定的`linux-gaokun3`内核（来自`gaokun3/linux`桌面树）已启用`CONFIG_VIRTUALIZATION=y`、`CONFIG_KVM=y`、`CONFIG_REMOTEPROC=y`、`CONFIG_QCOM_Q6V5_PAS=m`，并包含`qcom_pas_attach()`接管代码与`qcom/sc8280xp-huawei-gaokun3-el2.dtb`。因此EL1与EL2完全共用同一份已编译内核，不重新引入第二个内核编译包。

`gaokun3-el2-stub.efi`通过标准PE32+短名节区（严格≤8字节，运行时不依赖COFF字符串表）承载载荷：

- `.linux`（必需）：原`linux-gaokun3`的ARM64 EFI Stub `Image`；
- `.tcb`（可选）：内嵌`tcblaunch.exe`（运行时优先检查ESP覆盖文件，跨FAT卷扫描同目录→`\EFI\gaokun3\tcblaunch.exe`→`\tcblaunch.exe`）；
- `.qadsp` / `.qcdsp` / `.qslpi`（可选）：内嵌`qcadsp8280.mbn`、`qccdsp8280.mbn`、`qcslpi8280.mbn`（运行时优先检查ESP `\firmware\<firmware-name>`覆盖）；
- `.dtb` / `.initrd` / `.cmdline`（可选）：用于完整单文件独立EFI模式；当外部启动器已安装`EFI_DTB_TABLE_GUID`、`LINUX_EFI_INITRD_MEDIA_GUID`或传入有效内核命令行时，始终优先采用外部启动器提供的输入。

## 4. NixOS双模接入

`modules/gaokun3-el2.nix`在不设置任何`boot.loader.*`的前提下提供两种形态：

1. **包装`Image`模式（默认，自动适配`systemd-boot`等EFI-stub启动器）**：通过`gaokun3-el2.wrapKernel`极薄包装层（不重编内核，透传`modules`/`dtbs`/`dev`/`version`/`modDirVersion`与`override`）仅替换`$out/Image`，并将`hardware.deviceTree.name`设为`qcom/sc8280xp-huawei-gaokun3-el2.dtb`（优先级900，仍可被用户覆盖）。`systemd-boot`无需任何`extraFiles`，原生支持多代回滚、命令行编辑与`specialisation` EL1/EL2共存。该路径已在实机上验证通过（含KVM VHE、ADSP/CDSP/SLPI `attached`接管、SMMUv3/v2、GPU/Iris、音视频、指纹、Wi-Fi/蓝牙与`s2idle`休眠唤醒）。
2. **完整单文件EFI模式（`system.build.gaokun3El2Efi`）**：针对ARM64下`linux`命令不走`BS->StartImage`的启动器（如GRUB、Limine）或UEFI固件直启，提供打包了`.linux`+`.initrd`+`.dtb`+`.cmdline`+`.tcb`+`.q*`的单一EFI应用，启动器只需`chainloader` / `efi_chainload`即可（该路径尚未在第三方启动器上单独实测）。

## 5. 许可证与专有文件边界

- `pkgs/gaokun3-el2`（纯开源stub与`gaokun3-el2-wrap`工具）：融合BSD-3-Clause与GPL-2.0-only代码，不含任何专有固件或`tcblaunch.exe`，整体许可为`GPL-2.0-only`，可进入公开二进制缓存；
- `pkgs/tcblaunch-gaokun3`：直接从Microsoft Public Symbol Server（`https://msdl.microsoft.com/download/symbols/tcblaunch.exe/B3789A1Aec000/tcblaunch.exe`，版本`10.0.22621.382`）拉取的微软签名二进制，标记为`unfree`（不可再分发，禁止上传公开二进制缓存）；基础EL1 profile不依赖该包；
- `pkgs/linux-firmware-gaokun3`：UUP来源的机型DSP固件，同样标记为`unfree`；组装后的含固件/含`tcblaunch` EFI产物仅限用户本地构建使用。
