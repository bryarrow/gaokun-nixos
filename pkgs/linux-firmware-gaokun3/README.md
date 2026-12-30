# linux-firmware-gaokun3

安装华为MateBook E Go 2023（gaokun3 / SC8280XP）使用的机型专用MBN、DSP服务
数据及SLPI传感器配置数据。可由linux-firmware单独提供的音频拓扑由
[`audioreach-topology-gaokun3`](../audioreach-topology-gaokun3/README.md)提供。

## 来源与获取方式

文件来自Windows Update中的Huawei设备驱动更新：

```text
设备产品GUID: {e1b94e53-0f20-5d01-abfc-cfb348544a31}
UpdateID:      a606d559-eafb-4787-96f4-66dc75891849
Revision:      1
版本:          200.0.10.0
```

微软FE3返回的是约10分钟有效的签名下载URL，因此包不固定这些URL。
`fetch-uup.py`使用固定更新身份向Windows Update换取新地址，只请求以下7个CAB，
并在写入Nix输出前验证微软文件摘要和固定SHA-256。

| CAB | SHA-256 | 提取的文件 |
| --- | --- | --- |
| `qcsubsys_ext_adsp8280.cab` | `6c5fa374afe3753b45b126e04d3078760251d5036900fe9c90bee47c272fcb07` | `adspr.jsn`、`adspua.jsn`、`battmgr.jsn`、`qcadsp8280.mbn` |
| `qcsubsys_ext_cdsp8280.cab` | `5bae66febba91f116cfbf2a304ec1c6b78e824bb2d0a864059bb7cb05ce685b3` | `cdspr.jsn`、`qccdsp8280.mbn` |
| `qcsubsys_ext_scss8280.cab` | `41291d2875f1dd6b2100fc513af02e6dfe1a0f79997102134ae9570eb845dfe8` | `qcslpi8280.mbn`、`RSCS.bin` |
| `qcdx8280.cab` | `d762d48d369e8fb56cf9c2cf37e99d01cb0eef2190eaf355145bc078099a478f` | `qcdxkmsuc8280.mbn`、`qcvss8280.mbn` |
| `qctreeextoem8280.cab` | `32059eafc32bc1464fd21991e6c113426137416ffdc2778fca6d3a3fe931d1d8` | `fingerpr.mbn` |
| `gfspi.cab` | `cabdd4f9ee840456358e502c8871f2013cc040040f7ea752a9654f006c1f140d` | `gaokun3-goodix-cfg.bin`（自`gfspi.dll`偏移`0x83e5e`截取224字节） |
| `qcsensorsconfigqrd8280.cab` | `c7ff3765581ddb599e879daf02ccfc1b5749072ed275a0772f0c7cda37ae8131` | 26个传感器JSON配置、`sns_reg_config`（转LF并重命名为`sns_reg.conf`）与6个`socinfo`标识文件 |

7个规范化CAB组成固定输出派生的递归哈希：

```text
sha256-kcZZb8ZHer8t58EJ/uqcCu3TgQw6b/9+GvwzSZRpqMg=
```

下载脚本只使用Python标准库，不再携带UUPMediaCreator或.NET运行时。FE3使用微软专用
ECC更新根证书，脚本内固定了从Microsoft PKI仓库取得的公开根证书；根证书SHA-256为
`CACA93B9D23D2B6FA76E8B8471931E0DF3EC6F63AF3CDB8936C41954A1872326`。
SOAP请求结构移植自UUPMediaCreator，其MIT许可文本保存在
`LICENSE.uup-media-creator`。

## 安装的文件

普通安装阶段完全离线。它从已锁定CAB中解出以下两类内容：

1. 11个内核/DSP/指纹固件文件，安装到`$out/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/`：

| 文件 | SHA-256 |
| --- | --- |
| `adspr.jsn` | `e9ba7199626b0c03f2ec02822d744f678ad567fe0625a28fe5f5908b7281e9db` |
| `adspua.jsn` | `d65dc1aedce2c1131da8ffaed7dcffc05cc9c58da491e0c39acb2ac5b3f4bc1d` |
| `battmgr.jsn` | `b8aad1d149128f414eb1fd6fcbb6e0a5b7dabcd2cba001599e1ce9a0e2e291a4` |
| `cdspr.jsn` | `7e46c515ab1bb012768be6e961eca69b1c8aad9af1cbac886b3b5ae8d4228f64` |
| `fingerpr.mbn` | `b081543c7b6ae4360969007836747601e8c48ec48a8335a5479e45ec0e34355a` |
| `gaokun3-goodix-cfg.bin` | `273537378e759cc19b829c6c5a3b5226da603b55f96be6bcdf9a2e66c6c26725` |
| `qcadsp8280.mbn` | `36cd002e786011bb8b2bc22e7b030bd1af98c1d32f55856aeba70c6ac48714c0` |
| `qccdsp8280.mbn` | `5934adcf21028401756f373fb2fc4b74bc56973f3f700c8a68952ef95897cac8` |
| `qcdxkmsuc8280.mbn` | `87ffe7e65f4ebeb39bf8372962cc6283e649cc2fcddc10b962a32c661ed3cff5` |
| `qcslpi8280.mbn` | `9c1ce6f51fc51b624906966b2ca3865f51b8922df07c22262f831aa923c51cad` |
| `qcvss8280.mbn` | `77de47f764419559c762763c0c53a772541694c95ef337a6f23e15be94d6c5e2` |

其中`fingerpr.mbn`（TrustZone指纹TA镜像）与`gaokun3-goodix-cfg.bin`（Goodix
GDIX5125配置模板）供内核`qcom_qseecom_fpcmd`通过`kernel_read_file_from_path()`
直接读取，须保持未压缩形式；启用`services.fprintd.enable`时，
`modules/gaokun3.nix`会通过`systemd.tmpfiles.rules`将`/vendor/firmware/`下的
默认路径链接到本包输出中的这两个文件。

2. 35个SLPI传感器伴随数据与配置文件，安装到`$out/share/gaokun3/hexagonrpcd-root/`（独立于`lib/firmware/`以避免NixOS固件压缩，供`hexagonrpcd`以只读方式挂载）：
   - `dsp/sdsp/RSCS.bin`（来自`qcsubsys_ext_scss8280.cab`，SHA-256 `a8f15b3dbb6636d50d1de2798d3530b1054b9b24f8409fd294f34e751ce1063d`）；
   - `sensors/config/*.json`（26个传感器驱动JSON配置，CRLF转换为LF）、`sensors/sns_reg.conf`（由`sns_reg_config`转LF得到）与`socinfo/*`（6个SoC标识文件，均来自`qcsensorsconfigqrd8280.cab`）；
   - `sensors/registry/registry`（0字节空标记文件，使SLPI回退使用默认启用的传感器配置）。
   - 全部35个文件的逐项SHA-256校验清单固定在同目录[`hexagonrpcd-root.sha256`](hexagonrpcd-root.sha256)中，并在`installCheckPhase`中严格校验。

安装检查还会断言音频拓扑和兼容链接不在这个输出中，许可边界不会重新混合。

UUP包没有附带新的再分发许可，CAB中也没有独立许可文本。由于目前不能确认这些文件的
再分发条件，本包使用Nix的通用`unfree`分类，不声明为`unfreeRedistributable`。用户
显式允许`unfree`只能表示同意本地构建或使用，不代表因此取得公开上传构建输出到二进制
缓存的授权。

## 验证与更新

```sh
nix build .#linux-firmware-gaokun3
```

当固定输出不在本地store或缓存中时，构建会连接Windows Update换取短期URL。微软返回
相同CAB时递归哈希匹配；内容、文件集合或版本变化时构建失败。

更新时按以下顺序操作：

1. 确认新版本的设备GUID、UpdateID、修订号和7个目标CAB的摘要映射。
2. 更新`fetch-uup.py`中的身份、版本、目标CAB及固定SHA-256。
3. 先运行脚本取得新CAB，核对其中11个固件（含`gfspi.dll`中224字节Goodix模板偏移与CRC-32）及35个`hexagonrpcd-root`传感器伴随文件的内容和硬件兼容性，并更新`hexagonrpcd-root.sha256`。
4. 计算CAB目录的递归哈希，更新`default.nix`中的`outputHash`。
5. 同步修改本文的版本、CAB表和文件SHA-256。
