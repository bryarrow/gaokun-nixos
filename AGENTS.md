# AGENTS.md

本仓库为华为 MateBook E Go 2023（gaokun3，Snapdragon 8cx Gen 3 / SC8280XP）提供 NixOS 支持。仓库负责 Nix 打包、NixOS 硬件 profile、overlay、安装镜像和文档。

Linux桌面内核与板级支持由 [gaokun3/linux](https://github.com/gaokun3/linux) 维护，是本仓库面向 Linux 上游的主要贡献目标。本仓库固定其不可变提交和源码哈希，不保存内核补丁。

## 1. Repository Layout & Boundaries

### 内核

- `gaokun3/linux` 是桌面 Linux 内核、设备树和板级配置的上游代码树。
- 本仓库固定`gaokun3/linux`的不可变 commit 和源码 hash，不跟随移动的分支头。
- 本仓库不保存 `patches/`、`dts/`，不维护 patch queue，也不在 Nix 中重放补丁。
- 内核源码、版本和配置 pin 位于 `pkgs/linux-gaokun3/pins.nix`。
- 内核配置片段位于 `pkgs/linux-gaokun3/config/`，只保存 NixOS 侧需要审查的增量；不要复制完整的 `gaokun3_defconfig`。
- 内核改动应提交到 `gaokun3/linux`，不要修改 `fetchFromGitHub` 得到的源码树。

### 软件包

- 每个包使用独立目录：`pkgs/<name>/default.nix`。
- 包的源码 pin、配置和数据放在该包目录内。不要新增顶层 `nix/`、`nix/pins.nix`、`nix/config` 或全局 `pins.nix`。
- 只有一个源码来源时，直接把 `rev` 和 `hash` 写在 `default.nix`；只有多个源码或升级频繁的包才使用包内 `pins.nix` 或 `sources.nix`。
- 固件、UCM 配置、设备工具和 EL2 组件分别归属各自的包目录，不要集中放在顶层 `firmware/` 或 `tools/`。
- 能从上游源码构建的组件优先使用 `fetchFromGitHub` 加构建步骤，不优先分发预编译二进制。
- 无法从源码构建的二进制必须记录来源、版本、hash、许可证和无法构建的原因。

### NixOS profile 与模块

- 基础 profile：`modules/gaokun3.nix`
- EL2 profile：`modules/gaokun3-el2.nix`，应导入基础 profile。
- 安装镜像模块：`modules/installer.nix`
- 采用 nixos-hardware 风格：profile 通过导入启用，不提供 `hardware.gaokun3.enable`。
- profile 只用标准 NixOS 选项，并尽量使用 `lib.mkDefault`。不要为 `boot.kernelPackages`、`hardware.firmware`、`nix.settings` 再包一层自定义选项。
- profile 不选择启动器，不设置 `boot.loader.*`；启动器选择属于用户配置。
- 不要替用户接受 unfree 许可。`allowUnfreePredicate` 应由用户配置。
- EL1 通过 `hardware.deviceTree` 声明设备树；启动器负责把 DTB 传给内核。
- EL2 使用独立 EFI 应用，启动器只需要启动该应用。不要重新引入 `boot.loader.systemd-boot.extraFiles` 或任何启动器相关的驱动安装逻辑。
- 不要重新引入单独的 `linux-gaokun3-el2` 内核包；EL1 和 EL2 共用同一个内核。

### 其他目录

- `overlays/default.nix`：向用户的包集合暴露本仓库的包和内核包集合。
- `checks/default.nix`：`nix flake check` 运行的 flake 接口、overlay、NixOS profile 评估检查，以及 aarch64 上的包构建检查。
- `docs/`：用户和贡献者文档。
- `docs/dev/`：跨包和子系统的架构说明。
- `scripts/`：内核 pin 更新等仓库维护脚本。
- `docs/README.md`：文档索引；`docs/TODO.md`：开放任务。

## 2. Development Workflow & Verification

### 基本要求

- 修改前先读对应包或子系统的 `README.md`、`docs/dev/` 中的架构文档。
- 不要凭记忆写 `CONFIG_*`、设备树 compatible、NixOS 选项名或内核模块名；从固定内核树、nixpkgs 源码或 `nix eval` 中核实。
- 把修复放在所属层：
  - 内核和板级支持：`gaokun3/linux`
  - 固件和第三方组件：各自上游
  - Nix 打包、NixOS profile、overlay、安装镜像和文档：本仓库
- 代码、脚本和配置保持与主机无关，不写个人路径、主机名、网络地址或凭据。
- 本仓库使用 jj 管理；不要重写已发布历史。推送由用户完成。
- 不要提交 `result` 符号链接、构建目录或生成文件。

### 内核更新

- 只能修改 `pkgs/linux-gaokun3/pins.nix` 来更新内核 commit、源码 version、桌面发行版打包修订、`LOCALVERSION`和源码 hash。
- 不要跟随移动的分支头，不要使用 `lib.fakeHash`。
- 更新后确认 `modDirVersion` 与内核树中的 `CONFIG_LOCALVERSION` 一致。
- 新内核可能改变 Kconfig 符号；用源码确认后同步调整 `config/` 片段和 `checks` 中的符号断言。
- 不要修改上游的 `gaokun3_defconfig`；它来自固定代码树。

### 新增包

- 新建 `pkgs/<name>/default.nix`，把源码 pin、配置和本地数据放在该目录。
- 在 flake 的 `packages` 输出中暴露包，需要时加入 `overlays/default.nix`。
- 为关键配置、构建或接口增加 `checks` 项。
- 如果包有独立的使用、输入、输出或更新方式，在包目录内写 `README.md`。

### 常用验证命令

```sh
nix flake check --no-build
nix build .#checks.aarch64-linux.module-gaokun3
nix build .#linux-gaokun3
nix flake check
nix build .#installer-iso
nix run nixpkgs#lychee -- --offline --include-fragments --no-progress .
```

- `nix flake check --no-build` 只做评估，必须保持可用。不要在评估阶段依赖 import-from-derivation 或已经构建出的 store path。
- `nix flake check` 会构建内核等检查项，耗时较长；回答配置问题时先评估或读源码，不要默认启动完整内核编译。
- CI 不能证明硬件可用。设备上的启动、休眠、音频、Wi-Fi、蓝牙、摄像头、USB-C 和 EL2 结果必须以冷启动日志、`journalctl`、`dmesg`、`/proc/config.gz` 等硬件证据为准。
- 涉及设备的验证由用户执行；需要日志时向用户索取，不要假设结果。

### 硬件安全

以下操作必须先得到用户明确确认，并优先由用户执行：

- 写入磁盘或修改分区；
- 修改 ESP 或启动项；
- 写入 EC 充电阈值；
- 触发未验证的 TrustZone SMC；
- 运行未经测试的 EL2 启动链。

## 3. Language & Documentation Conventions

### 语言

- 开发者交流、开发者文档（`docs/dev/`、包目录内的 `README.md`、`docs/TODO.md`）、本仓库自有代码注释和提交信息：简体中文。
- 内核源码、上游补丁和上游项目文件保持原文语言，不要翻译上游注释。
- 运行时日志（`dmesg`、systemd journal 中脚本日志）：英文。
- 面向用户的文档：英文和简体中文各一份。现有文档使用 `_en.md` / `_zh.md` 后缀时继续保持该约定；新增或修改时同步更新两种语言。如果当前只更新了一种，必须在提交说明中注明另一种尚未同步。
- 面向用户的 CLI 和脚本输出：简体中文，必要时提供英文。
- Nix 代码、选项名、路径、标识符和 NixOS 术语保持英文。

### 面向用户的文案与术语

适用范围包括用户文档、包 README 和用户可见脚本输出：

- **语气**：面向熟悉技术的用户，使用规范书面语；不要使用聊天式口语、过度简化的表达或不自然直译。
- **终端输出**：保持正式、简洁。不要输出原始 Markdown 语法（如 `**bold**`），也不要在默认 GBK/CP936 终端中使用难显示的表情符号；需要前缀时使用 `错误：`、`注意：`。
- **中文推荐用词**：
  - 未验证行为：`……尚未实测` / `……还未上机测试` / `……还没有实测过`
  - 不可用功能：`因……，○○无法使用` / `暂时不可用` / `尚不能正常工作`
  - 状态与路径：`……已开启` / `未关闭` / `已关闭`、`安装文件所在目录`
  - 错误：`无法连接……` / `无法读取……` / `无法打开……` / `未找到……` / `无法获取……`
  - 磁盘与安装：`写入磁盘` / `修改磁盘` / `安装至` / `安装完成后` / `选择安装位置` / `校验` / `空间不足`
  - 技术精确性：`导致磁盘分区处于不完整状态`、`卸载流程仅完成一部分`、`默认引导文件（BOOTAA64.EFI）`、`安装启动管理器（systemd-boot）`
- **英文推荐用词**：使用 `is enabled` / `is disabled`、`Installation target`、`NixOS will be installed into…`、`Directory containing installation files`、`leave disk partitions in an incomplete state`。
- **统一术语**：
  - boot manager → 启动器
  - boot entry → 启动项
  - device tree → 设备树
  - kernel command line → 内核命令行
  - hardware profile → 硬件 profile
  - binary cache → 二进制缓存
  - module directory → 模块目录
  - installation image → 安装镜像
  - firmware → 固件
  - EL1 / EL2、systemd-boot、ESP、DTB、flake 等技术名称保持英文。
- **中文排版**：中文与行内英文、数字、`code` 之间不插入空格。

### 文档结构

- **`docs/` 顶层**只放用户和贡献者可读的文档：安装指南、FAQ、已知限制、发布说明、EL2 用户说明等。
- **`docs/dev/`** 放跨包和子系统架构、设计理由和实现约束，例如内核源码与配置、NixOS profile、EL2 EFI 应用、工具与固件来源。
- **包目录内的 `README.md`** 记录该包的用途、输入、输出、pin 更新方式和验证方法。
- **`docs/README.md`** 是文档索引；**`docs/TODO.md`** 记录开放任务。
- 不要把开发者设计文档或计划文件放在 `docs/` 顶层。
- 不要在仓库中提交调试日记、按时间顺序记录试错过程的日志、`*-plan.md` 或实验数据；这些内容属于提交信息和 issue/PR。
- 不要发明内部跟踪编号；引用 GitHub issue 或 PR。
- 代码注释解释不明显的硬件、内核或 NixOS 约束，不记录修改历史。
- 新增、移动或编辑文档后运行：

```sh
nix run nixpkgs#lychee -- --offline --include-fragments --no-progress .
```

- flake check 会在构建时检查文档链接

## 4. Licensing & Binary Sources

- 本仓库的原创代码与文档采用 **GNU General Public License v2.0 only（`GPL-2.0-only`）**，全文位于根目录 `LICENSE`；新建自有包时应在 `meta.license` 中声明 `lib.licenses.gpl2Only`，不要擅自改动已有第三方许可证声明。
- 保留所有第三方文件的版权声明和许可证文本。仓库整体许可证不覆盖固件、原厂二进制或上游工具；完整清单与二进制缓存边界见 `docs/dev/licensing.md`。
- 已知的第三方与专有来源包括：
  - `linux-firmware-gaokun3`（Windows Update UUP 来源的机型固件与指纹固件）：`unfree`（不可公开再分发，禁止上传公开二进制缓存；其下载脚本 `fetch-uup.py` 移植自 MIT 许可的 `UUPMediaCreator`，原文保留在 `LICENSE.uup-media-creator`）；
  - `tcblaunch-gaokun3`（Microsoft Public Symbol Server 拉取的微软签名 `tcblaunch.exe`）：`unfree`（不可公开再分发，禁止上传公开二进制缓存）；
  - `audioreach-topology-gaokun3`（`linux-firmware` 中的 SC8280XP AudioReach 拓扑）：`BSD-3-Clause`（`LICENCE.linaro`）；
  - `alsa-ucm-conf-gaokun3`：`BSD-3-Clause`（上游 `alsa-ucm-conf`）与 `GPL-2.0-only`（来自 `whitelewi1-ctrl/matebook-e-go-linux` 的 `sc8280xp.conf`）；
  - `libfprint-gaokun3`（`gaokun3/libfprint-gaokun`）：`LGPL-2.1-or-later`；
  - `libcamera-gaokun3`（`gaokun3/libcamera-gaokun`）：`LGPL-2.1-or-later`、`GPL-2.0-or-later` 与 `Apache-2.0`；
  - `gaokun3-el2`（纯开源 stub 与组装工具）：融合 `BSD-3-Clause`（`TravMurav/slbounce` / `gaokun3/macos`）与 `GPL-2.0-only`（`stephan-gh/qebspil`），有效分发许可为 `GPL-2.0-only`；内嵌 `tcblaunch-gaokun3` 或 DSP 固件后的组装产物受 `unfree` 约束，禁止上传公开二进制缓存；
  - `touchscreen-tuner` 与 `patch-nvm-bdaddr`：本仓库从零编写的自有实现，`GPL-2.0-only`。
- 优先从上游源码构建 UEFI 驱动和工具。必须分发预编译二进制时，记录来源、版本、hash、许可证，并确认对应源码的提供方式。
- 新增二进制 blob 前，必须确认来源和再分发许可，并得到用户明确同意。
- Nix 包的 `meta.license` 必须与实际许可证一致；无法准确判断时，先补齐来源和许可证信息，不要猜。
