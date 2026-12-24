# linux-firmware-gaokun3

安装华为MateBook E Go 2023（gaokun3 / SC8280XP）使用的机型专用MBN和DSP服务
数据。可由linux-firmware单独提供的音频拓扑由
[`audioreach-topology-gaokun3`](../audioreach-topology-gaokun3/README.md)提供。

## 来源与许可

固件文件取自
[bryarrow/linux-gaokun-buildbot](https://github.com/bryarrow/linux-gaokun-buildbot)
提交 `fd67d3549510ae90869cdd1e552bb41d0fb09da3` 的 `firmware/` 目录。该提交由
`default.nix` 中的 `fetchFromGitHub` 固定，完整源码树哈希为
`sha256-GlvEG5n48xjocNQ6XxYSuelZx6NbsKfX5G4B0gsZQfU=`。参考仓库在
`pkgs/firmware-gaokun3/default.nix` 中将该集合声明为
`unfreeRedistributable`，本包沿用该许可分类。

这些文件是设备厂商编译生成的MBN和JSON数据，没有可从上游源码构建对应文件的构建
入口，因此由本包固定来源提交后只安装明确列出的文件。通用WCN6855、QCA蓝牙和
Adreno固件仍由nixpkgs的`linux-firmware`提供。

包版本为 `0.1.0-fd67d35`。当前来源版本的逐文件 SHA-256 如下：

| 文件（相对于 `firmware/`） | SHA-256 |
| --- | --- |
| `qcom/sc8280xp/HUAWEI/gaokun3/adspr.jsn` | `549bb9c8e32dc6253d0d0ddde2ce5c26f75f8333d3e55861f297e169a9f3e5c0` |
| `qcom/sc8280xp/HUAWEI/gaokun3/adspua.jsn` | `982a99853495e34726b8e44697fdfad303334de0a67cbf6cde306c8f1731000b` |
| `qcom/sc8280xp/HUAWEI/gaokun3/battmgr.jsn` | `be8c6fba330908e4683fb6282761cb08485a302d6a66e09721e102e342f27236` |
| `qcom/sc8280xp/HUAWEI/gaokun3/cdspr.jsn` | `6d01cd7dce745204d5de20efe57e2511149ca2a5b48ee562fbedefda573ca465` |
| `qcom/sc8280xp/HUAWEI/gaokun3/qcadsp8280.mbn` | `ab9c3d4e3b84813ffdc14540fc8d955e84bca6dcb3e6f2c3d175c471d2b2710a` |
| `qcom/sc8280xp/HUAWEI/gaokun3/qccdsp8280.mbn` | `5934adcf21028401756f373fb2fc4b74bc56973f3f700c8a68952ef95897cac8` |
| `qcom/sc8280xp/HUAWEI/gaokun3/qcdxkmsuc8280.mbn` | `9e6ba820906079f6b77653ff0f90e9db52980fe3b51ab16d0575a3612d2a78d1` |
| `qcom/sc8280xp/HUAWEI/gaokun3/qcslpi8280.mbn` | `9c1ce6f51fc51b624906966b2ca3865f51b8922df07c22262f831aa923c51cad` |
| `qcom/sc8280xp/HUAWEI/gaokun3/qcvss8280.mbn` | `06f9ff1fb6f547055bf25b5591feb62b024dff7c9022ac4cd1c628e57f6dbd3f` |

## 输出与验证

包只把固定源码树中的4个JSON和5个MBN安装到 `$out/lib/firmware/`，供
`hardware.firmware` 合并。构建时还会断言拓扑及其别名不在这个输出中，防止许可边界
重新混在一起：

```sh
nix build .#linux-firmware-gaokun3
```

更新固件时，将 `default.nix` 中的 `rev`、`hash`、包版本和本文记录的逐文件SHA-256
同步更新。不要修改取回后的二进制内容。
