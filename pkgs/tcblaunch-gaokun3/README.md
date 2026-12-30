# tcblaunch-gaokun3

提供华为MateBook E Go 2023（`gaokun3` / SC8280XP）在EL2启动链中执行Qualcomm Secure Launch所需的旧版微软签名`tcblaunch.exe`。

## 来源与无法从源码构建的原因

Qualcomm QHEE的Secure Launch SMC接口（`0xC3000001`）在`SL_CMD_PREPARE`阶段会校验`tcblaunch.exe`的微软Authenticode签名链；因此无法从开源代码自行构建替代文件，必须使用微软官方签名的兼容版本。较新的Windows 11 ARM64更新可能调整Secure Launch错误回退路径，导致EL2跳板不再兼容。

本包直接从Microsoft Public Symbol Server拉取经过实机验证的Windows 11 22H2 ARM64版本：

- **下载URL**：`https://msdl.microsoft.com/download/symbols/tcblaunch.exe/B3789A1Aec000/tcblaunch.exe`
- **PE索引**：`TimeDateStamp=0xB3789A1A`，`SizeOfImage=0xec000`
- **版本**：`10.0.22621.382 (WinBuild.160101.0800)`
- **文件大小**：`854,832`字节
- **SHA-256**：`20679a1586d0211d1ff98730194bd53bbd10b7c844f3b6b3c6b404011b033b28`
- **Nix SRI哈希**：`sha256-IGeaFYbQIR0f+YcwGUvVO70Qt8hE87azxrQEARsDOyg=`

## 输出

本包将文件安装到：

```text
share/gaokun3/tcblaunch.exe
```

## 许可证与缓存约束

`tcblaunch.exe`为微软专有二进制文件，受Microsoft Public Symbol Server条款约束，不可公开再分发。本包使用Nix通用`unfree`分类（不声明为`unfreeRedistributable`）。用户需在自己的配置中通过`nixpkgs.config.allowUnfreePredicate`显式允许本包，且禁止将本包或内嵌了本包文件的衍生构建结果上传至公开二进制缓存。

基础EL1硬件profile（`nixosModules.gaokun3`）不依赖本包；仅在启用EL2硬件profile（`nixosModules.gaokun3-el2`）时使用。

## 验证

```sh
nix build .#tcblaunch-gaokun3
```

构建期间会由`fetchurl`校验固定SRI哈希，并在安装检查阶段复核文件字节数与SHA-256。
