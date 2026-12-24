# slbounce

`slbounce`是Qualcomm Secure Launch的另一种实现，作为UEFI运行期驱动挂接到
`ExitBootServices()`，在启动Linux前切换到EL2。

包从上游源码构建，并安装到以下路径：

```text
share/gaokun3/slbounceaa64.efi
```

加载到ESP时，将其部署为`\EFI\systemd\drivers\slbounceaa64.efi`。运行时还需要
用户自行取得Microsoft签名的兼容版`tcblaunch.exe`；本包不分发该二进制，也不从
Windows安装镜像中提取它。

## 来源与许可

构建固定使用以下上游提交：

- `TravMurav/slbounce`：`c090a8cdafa25e4c99df90f8d6f73f3805d9b397`；
- `ashwio/arm64-sysreg-lib`：`d421e249a026f6f14653cb6f9c4edd8c5d898595`；
- `ncroxon/gnu-efi`：`8b018e67212957de17629295718df48f49a418b`；
- `dgibson/dtc`：`3fbfdd08afd2a7a25b27433f6f5678c0fe694721`。

主项目使用BSD-3-Clause许可；子模块代码保留各自文件中的版权与许可声明。源码
提交和哈希记录在`default.nix`同目录的`sources.nix`中。

## 构建选项

默认仅在当前设备树适合EL2时切换，以便同一系统继续保留EL1启动项。若需要不检查
设备树而强制切换，可覆盖包参数：

```nix
pkgs.slbounce.override { slbounceAlwaysSwitch = true; }
```

该模式可能使依赖Qualcomm hypervisor服务的EL1驱动无法工作，应仅在已经验证的
EL2启动链中使用。

构建和验证命令：

```sh
nix build .#slbounce
```

升级上游或子模块时，需要同时更新`sources.nix`中的提交与哈希，并核对构建选项、
gnu-efi兼容性和输出文件名是否发生变化。构建成功不能证明Secure Launch或EL2
切换已在设备上正常工作。
