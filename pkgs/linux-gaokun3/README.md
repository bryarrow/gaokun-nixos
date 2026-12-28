# linux-gaokun3

为华为 MateBook E Go 2023（gaokun3 / SC8280XP）构建 Linux 内核。

内核使用 [gaokun3/linux](https://github.com/gaokun3/linux) 固定的桌面内核代码树。内核、设备树和板级支持由该仓库维护，本包不在构建时重放补丁。

## 输入

- `pins.nix`：固定源码 commit、内核版本、桌面发行版打包修订、`LOCALVERSION`和源码哈希。
- 上游代码树中的 `arch/arm64/configs/gaokun3_defconfig`：板级默认配置。
- nixpkgs 的 `buildLinux` 通用配置：发行版级别的内核配置。
- `config/default.nix`：本包需要显式控制的配置增量。

## 输出

包使用 nixpkgs 的 `buildLinux` 生成，提供 arm64 `Image`、设备树和内核模块。包版本跟随`gaokun3/packages`，由内核版本和打包修订组成；`modDirVersion` 仍必须等于内核源码版本加 `LOCALVERSION`。

## 更新

只修改 `pins.nix`。选择 `gaokun3/linux` 的不可变 commit，并同步记录源码哈希和`gaokun3/packages`使用的打包修订。不要跟随移动的分支头，也不要修改 `fetchFromGitHub` 得到的源码树。

更新后核对代码树中 `Makefile` 的内核版本与 `arch/arm64/configs/gaokun3_defconfig` 的 `CONFIG_LOCALVERSION`，确认它们与 `pins.nix` 一致。

## 验证

```sh
nix flake check --no-build
nix build .#linux-gaokun3
```

即使没有在本机构建内核，也应运行离线评估，确认 flake、overlay 和 NixOS profile 仍能正确引用本包。
