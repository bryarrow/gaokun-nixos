# gaokun3-el2

面向华为MateBook E Go 2023（`gaokun3` / SC8280XP）的独立ARM64 UEFI应用（`EFI_APPLICATION`），在单次Linux启动周期内依次完成EL2设备树确认、ADSP/CDSP/SLPI协处理器预加载、Qualcomm Secure Launch（EL1→EL2）切换以及Linux内核EFI Stub启动。

本包不依赖全局常驻UEFI驱动，也不依赖`boot.loader.systemd-boot.extraFiles`；若启动失败返回，会完整恢复`EFI_BOOT_SERVICES`表与CRC32并释放所有资源，不影响EL1 NixOS或Windows启动项。

## 架构与PE32+节区接口

`gaokun3-el2-stub.efi`通过`clang --target=aarch64-unknown-windows` + `lld-link`构建，不依赖EDK2或`gnu-efi`静态库。核心实现吸收自：

- `gaokun3/macos`的`efi/slbounce`（BSD-3-Clause）：不过滤`FirmwareVendor`（兼容华为BIOS 2.15与BIOS 9.01）、`sl_image.h` PE32+与Authenticode边界校验、`sl_map.h`固件内存图快照与`sl_live_stack`精准刷栈、`.text.Sl`常驻`EfiRuntimeServicesCode`与2 KiB对齐`sl_el2_park_vectors`、严禁在`SL_CMD_PREPARE`后触碰`tz_data`/`tcb_buf`；
- `stephan-gh/qebspil`与`gaokun3/macos`的`efi/adsp`（GPL-2.0-only）：`gk_region_reserved()`严格校验UEFI MemoryMap中`pil_adsp_mem`/`pil_slpi_mem`/`pil_nsp0_mem`保留内存完整且无重叠，在late `ExitBootServices()`回调执行`pil_finish_all()`（规避上游`qebspil`的500秒`Stall`缺陷）。

载荷通过`gaokun3-el2-wrap`（纯Python PE32+节区组装工具）追加为标准≤8字节PE短名节区：

| PE节区名 | 必需 | 用途与覆盖优先级 |
| --- | --- | --- |
| `.linux` | 是 | 待启动的ARM64 Linux EFI Stub `Image` |
| `.tcb` | 否 | 内置`tcblaunch.exe`；运行时优先查找ESP外部文件（同目录→`\EFI\gaokun3\tcblaunch.exe`→`\tcblaunch.exe`，跨FAT卷扫描），未找到时回退内置节区 |
| `.qadsp` / `.qcdsp` / `.qslpi` | 否 | 内置`qcadsp8280.mbn`、`qccdsp8280.mbn`、`qcslpi8280.mbn`；运行时优先查找ESP `\firmware\<firmware-name>`，未找到时回退内置节区 |
| `.dtb` | 否 | 内置EL2设备树；若启动器已安装`EFI_DTB_TABLE_GUID`则优先复用外部设备树 |
| `.initrd` | 否 | 内置initrd；若启动器未注册`LINUX_EFI_INITRD_MEDIA_GUID`则注册临时`EFI_LOAD_FILE2_PROTOCOL` |
| `.cmdline` | 否 | 默认内核命令行；若启动器传入了有效`LoadOptions`则优先使用启动器参数 |

## 输出

- `share/gaokun3/gaokun3-el2-stub.efi`：纯开源、不含专有固件的独立EFI应用stub；
- `bin/gaokun3-el2-wrap`：PE32+节区组装与结构校验工具；
- `passthru.wrapKernel`：将已有`linux-gaokun3`的`Image`零重编包装为独立EL2 EFI应用，透传`modules`/`dtbs`/`dev`/`version`/`modDirVersion`；
- `passthru.buildStandaloneEfi`：组装包含`.linux`/`.initrd`/`.dtb`/`.cmdline`/`.tcb`/`.q*`的完整单文件EFI应用，供GRUB `chainloader`、Limine `efi_chainload`或UEFI固件直启使用。

## 来源与许可

本包固定使用以下上游源码提交（记录在`sources.nix`）：

- `stephan-gh/qebspil`：`8e4d9e676a3b3afe136cda9b953a2139ff1a32d0`（GPL-2.0-only）
- `ncroxon/gnu-efi`：`1fee8ab566ce91b9cbab9f2c85db96566d79063b`（仅头文件）
- `dgibson/dtc`：`2d10aa2afe35527728db30b35ec491ecb6959e5c`（仅只读`libfdt`）

`gaokun3-el2`纯stub包不包含任何专有固件或`tcblaunch.exe`，合并BSD-3-Clause与GPL-2.0-only源码后的有效分发许可为`GPL-2.0-only`。当用户或NixOS模块通过`wrapKernel` / `buildStandaloneEfi`嵌入`linux-firmware-gaokun3`或`tcblaunch-gaokun3`时，组装结果受对应专有文件`unfree`约束，不可上传至公开二进制缓存。

## 验证

```sh
nix build .#gaokun3-el2
```

构建过程会自动运行宿主C单元测试（`tests/host_test.c`）与`wrap-el2-efi.py`结构校验测试。`wrapKernel`包装`Image`模式（`systemd-boot`路径）已在华为MateBook E Go 2023设备上完成冷启动与`s2idle`休眠唤醒实测，KVM VHE硬件虚拟化、SMMUv3/v2、ADSP/CDSP/SLPI接管（`attached`）、物理扬声器与麦克风、GPU与Iris硬编解码、指纹识别、摄像头枚举及WCN6855 Wi-Fi/蓝牙均工作正常；`buildStandaloneEfi`在GRUB/Limine等启动器上的链式启动路径尚未单独实测。
