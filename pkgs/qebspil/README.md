# qebspil

`qebspil`是一个UEFI驱动，在`ExitBootServices()`之前根据设备树启动已启用的
remoteproc，适合由EL2内核接管已经启动的ADSP、CDSP和SLPI等协处理器。

包从上游源码构建，并安装到以下路径：

```text
share/gaokun3/qebspilaa64.efi
```

加载到ESP时，将其部署为`\EFI\systemd\drivers\qebspilaa64.efi`。驱动使用的
remoteproc固件不属于本包，必须根据设备树中的`firmware-name`放入同一ESP的
顶层`/firmware`目录。

## 来源与许可

构建固定使用以下上游提交：

- `stephan-gh/qebspil`：`8e4d9e676a3b3afe136cda9b953a2139ff1a32d0`；
- `ncroxon/gnu-efi`：`1fee8ab566ce91b9cbab9f2c85db96566d79063b`；
- `dgibson/dtc`：`2d10aa2afe35527728db30b35ec491ecb6959e5c`。

主项目使用GPL-2.0-only许可。gnu-efi和libfdt的代码仍保留各自文件中的版权与许可
声明。源码提交和哈希记录在`default.nix`同目录的`sources.nix`中。

## 构建选项

默认只启动设备树中具有`qcom,broken-reset`属性的remoteproc。需要启动全部已启用
的remoteproc时，可覆盖包参数：

```nix
pkgs.qebspil.override { qebspilAlwaysStart = true; }
```

该模式要求设备树完整描述平台上的remoteproc，变更前应先在目标设备上验证。

构建和验证命令：

```sh
nix build .#qebspil
```

升级上游或子模块时，需要同时更新`sources.nix`中的提交与哈希，并核对构建选项和
输出文件名是否发生变化。构建成功不能证明固件组合或协处理器启动流程已在设备上
正常工作。
