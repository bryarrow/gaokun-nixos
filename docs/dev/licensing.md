# 许可证、第三方来源与二进制缓存合规说明

本文记录`gaokun-nixos`原创代码的许可证边界、全部软件包的第三方来源与许可文本位置，以及专有文件（`unfree`）在本地构建和二进制缓存分发上的合规约束。

## 1. 本仓库原创代码许可证

本仓库的原创代码与文档采用 **GNU General Public License v2.0 only（`GPL-2.0-only`）** 发布，许可证全文位于根目录[LICENSE](../../LICENSE)。

适用范围包括：

- 顶层编排与Nix配置：[flake.nix](../../flake.nix)、[modules/](../../modules/)、[overlays/default.nix](../../overlays/default.nix)、[checks/default.nix](../../checks/default.nix)及各`pkgs/*/default.nix`打包表达式；
- 自有工具源码：[pkgs/patch-nvm-bdaddr](../../pkgs/patch-nvm-bdaddr/README.md)、[pkgs/touchscreen-tuner](../../pkgs/touchscreen-tuner/README.md)、[pkgs/gaokun3](../../pkgs/gaokun3/default.nix)；
- [pkgs/gaokun3-el2](../../pkgs/gaokun3-el2/README.md)中的本仓库原创代码与组装脚本（与BSD-3-Clause的`slbounce`/`gaokun3/macos`衍生文件及GPL-2.0-only的`qebspil`共同链接为`GPL-2.0-only`产物）；
- 本仓库自有文档。

第三方文件、上游源码及专有二进制均保留各自的版权声明与许可证条款，不受仓库整体许可证覆盖。

## 2. 软件包许可证与来源矩阵

| 软件包 | 许可证（SPDX / Nix） | 上游来源 | 随附许可文件 | 允许公开二进制缓存 |
| --- | --- | --- | --- | --- |
| `linux-gaokun3` | `GPL-2.0-only`（`gpl2Only`） | [gaokun3/linux](https://github.com/gaokun3/linux) | 内核源码树内`COPYING` / `LICENSES/` | 是 |
| `linux-firmware-gaokun3` | `unfree` | Windows Update FE3（Huawei设备更新`200.0.10.0`的7个CAB） | 见第3节（脚本参考许可：[LICENSE.uup-media-creator](../../pkgs/linux-firmware-gaokun3/LICENSE.uup-media-creator)） | **否** |
| `audioreach-topology-gaokun3` | `BSD-3-Clause`（`bsd3`） | `linux-firmware`标签`20261124`的`LENOVO/21BX/audioreach-tplg.bin` | `$out/share/licenses/audioreach-topology-gaokun3/LICENCE.linaro` | 是 |
| `alsa-ucm-conf-gaokun3` | `BSD-3-Clause`、`GPL-2.0-only`（`[ bsd3 gpl2Only ]`） | `nixpkgs`的`alsa-ucm-conf` + [whitelewi1-ctrl/matebook-e-go-linux](https://github.com/whitelewi1-ctrl/matebook-e-go-linux)的`sc8280xp.conf` | [LICENSE.gpl2](../../pkgs/alsa-ucm-conf-gaokun3/LICENSE.gpl2)及`$out/share/licenses/alsa-ucm-conf-gaokun3/LICENSE.gpl2` | 是 |
| `patch-nvm-bdaddr` | `GPL-2.0-only`（`gpl2Only`） | 本仓库原创（Python） | 根目录[LICENSE](../../LICENSE) | 是 |
| `touchscreen-tuner` | `GPL-2.0-only`（`gpl2Only`） | 本仓库原创（Rust + GTK4，不复用外部触控调参项目源码） | 根目录[LICENSE](../../LICENSE) | 是 |
| `libfprint-gaokun3` | `LGPL-2.1-or-later`（`lgpl21Plus`） | [gaokun3/libfprint-gaokun](https://github.com/gaokun3/libfprint-gaokun) | 上游源码树内`COPYING` | 是 |
| `libcamera-gaokun3` | `LGPL-2.1-or-later`、`GPL-2.0-or-later`、`Apache-2.0` | [gaokun3/libcamera-gaokun](https://github.com/gaokun3/libcamera-gaokun)（`pipeline/qcom-ife/gaokun/*`为Apache-2.0） | 上游源码树内`LICENSES/` | 是 |
| `pipewire-gaokun3` | `MIT`（继承`nixpkgs.pipewire`） | `nixpkgs` `pipewire.override`（链接`libcamera-gaokun3`） | 上游源码树内`LICENSE` | 是 |
| `wireplumber-gaokun3` | `MIT`（继承`nixpkgs.wireplumber`） | `nixpkgs` `wireplumber.override`（链接`pipewire-gaokun3`） | 上游源码树内`LICENSE` | 是 |
| `hexagonrpc-gaokun3` | `GPL-3.0-only`（继承`nixpkgs.hexagonrpc`） | `nixpkgs` `hexagonrpc`（[linux-msm/hexagonrpc](https://github.com/linux-msm/hexagonrpc)） + [gaokun3/packages](https://github.com/gaokun3/packages) CR剥离补丁 | 上游源码树内`COPYING` | 是 |
| `libssc-gaokun3` | `GPL-3.0-only`（继承`nixpkgs.libssc`） | `nixpkgs` `libssc`（[DylanVanAssche/libssc](https://codeberg.org/DylanVanAssche/libssc)） + [gaokun3/packages](https://github.com/gaokun3/packages) TCS3701/SLPI补丁 | 上游源码树内`COPYING` | 是 |
| `iio-sensor-proxy-gaokun3` | `GPL-3.0`（继承`nixpkgs.iio-sensor-proxy`） | `nixpkgs` `iio-sensor-proxy.override`（链接`libssc-gaokun3`并附带`99-gaokun3-sensors.rules`） | 上游源码树内`COPYING` | 是 |
| `tcblaunch-gaokun3` | `unfree` | Microsoft Public Symbol Server（Windows 11 22H2 ARM64 `10.0.22621.382`） | 见第3节 | **否** |
| `gaokun3-el2`（纯开源stub） | `GPL-2.0-only`（`gpl2Only`） | 融合[TravMurav/slbounce](https://github.com/TravMurav/slbounce) / [gaokun3/macos](https://github.com/gaokun3/macos)（BSD-3-Clause）与[stephan-gh/qebspil](https://github.com/stephan-gh/qebspil)（GPL-2.0-only），另使用`ncroxon/gnu-efi`头文件与`dgibson/dtc`的`libfdt` | `$out/share/licenses/gaokun3-el2/COPYING.gpl2` | 是（仅纯stub） |
| `gaokun3` | `GPL-2.0-only`（`gpl2Only`） | 本仓库默认入口说明包 | 根目录[LICENSE](../../LICENSE) | 是 |
| `installer-iso` | 组合镜像（含`linux-firmware-gaokun3`） | NixOS最小安装镜像 + 本仓库模块与包 | 镜像内含各组件对应许可 | **否**（含`unfree`固件） |

## 3. 专有文件与无法从源码构建的二进制说明

### 3.1 `linux-firmware-gaokun3`

- **来源**：Windows Update FE3上面向Huawei设备产品GUID `{e1b94e53-0f20-5d01-abfc-cfb348544a31}`发布的更新`a606d559-eafb-4787-96f4-66dc75891849`（版本`200.0.10.0`，修订`1`）中的7个CAB（含提取`RSCS.bin`的`qcsubsys_ext_scss8280.cab`与提取传感器JSON配置及SoC标识的`qcsensorsconfigqrd8280.cab`），详见[pkgs/linux-firmware-gaokun3/README.md](../../pkgs/linux-firmware-gaokun3/README.md)。
- **无法从源码构建的原因**：包含高通ADSP/CDSP/SLPI/GPU/视频协处理器签名固件、SLPI传感器伴随数据（`RSCS.bin`及厂商板级传感器校准/寄存器配置）、TrustZone指纹TA（`fingerpr.mbn`）及Goodix传感器二进制配置模板（`gaokun3-goodix-cfg.bin`），硬件签名校验与SLPI注册表初始化依赖厂商原始文件。
- **许可与缓存约束**：CAB内未附带公开再分发许可，因此明确标记为通用`lib.licenses.unfree`而非`unfreeRedistributable`。用户显式配置`allowUnfreePredicate`仅表示在本地获取与使用，不构成公开再分发或上传至公开二进制缓存的授权。
- **下载脚本第三方声明**：`pkgs/linux-firmware-gaokun3/fetch-uup.py`的SOAP请求结构参考并移植自[matebook-e-go/UUPMediaCreator](https://github.com/matebook-e-go/UUPMediaCreator)（Copyright (c) Gustave Monce and Contributors，MIT许可），其完整MIT许可文本保留在[pkgs/linux-firmware-gaokun3/LICENSE.uup-media-creator](../../pkgs/linux-firmware-gaokun3/LICENSE.uup-media-creator)。

### 3.2 `tcblaunch-gaokun3`

- **来源**：Microsoft Public Symbol Server（`https://msdl.microsoft.com/download/symbols/tcblaunch.exe/B3789A1Aec000/tcblaunch.exe`，Windows 11 22H2 ARM64 `10.0.22621.382`，`854,832`字节），详见[pkgs/tcblaunch-gaokun3/README.md](../../pkgs/tcblaunch-gaokun3/README.md)。
- **无法从源码构建的原因**：高通QHEE Secure Launch SMC（`0xC3000001`）会校验`tcblaunch.exe`的微软Authenticode签名链，必须使用微软签名的兼容版本。
- **许可与缓存约束**：受Microsoft Public Symbol Server条款约束，标记为`lib.licenses.unfree`，禁止公开再分发或上传至公开二进制缓存。基础EL1硬件profile不依赖该包。

### 3.3 EL2组装产物与安装镜像的边界

- `pkgs/gaokun3-el2`自身只包含纯开源stub与`gaokun3-el2-wrap`工具（`GPL-2.0-only`），不含任何专有文件，可进入公开二进制缓存。
- 当`modules/gaokun3-el2.nix`调用`gaokun3-el2.wrapKernel`或`gaokun3-el2.buildStandaloneEfi`将`tcblaunch-gaokun3`与`linux-firmware-gaokun3`中的DSP固件内嵌到EFI产物中后，生成的包装`Image`与`system.build.gaokun3El2Efi`包含专有载荷，必须视为不可公开再分发的本地产物，禁止上传公开二进制缓存。
- 同理，`installer-iso`包含`linux-firmware-gaokun3`，不得作为公开二进制缓存或公开镜像直接分发专有固件内容，除非明确确认符合对应厂商条款。

## 4. 新增第三方文件与二进制的准入要求

- 优先从上游源码以`fetchFromGitHub`加构建步骤打包，不优先引入预编译二进制。
- 新增任何第三方源码或配置时，必须核对上游许可证与`GPL-2.0-only`的兼容性，并在包目录内保留上游版权与许可文本。
- 新增任何专有或无法从源码构建的二进制前，必须记录来源、版本、哈希、许可证及无法构建的原因，得到维护者明确同意，并在`meta.license`与本文中同步更新。
