# alsa-ucm-conf-gaokun3

本包以固定版本的`alsa-ucm-conf`为基础，安装完整的ALSA UCM2配置树，并替换
SC8280XP的机型入口配置。输出根目录可以直接用作`ALSA_CONFIG_UCM2`。

## 输入与来源

- 基础UCM2树来自`nixpkgs`的`alsa-ucm-conf`，使用上游BSD-3-Clause许可。
- `sc8280xp.conf`取自
  [whitelewi1-ctrl/matebook-e-go-linux](https://github.com/whitelewi1-ctrl/matebook-e-go-linux)，
  并与
  [bryarrow/linux-gaokun-buildbot](https://github.com/bryarrow/linux-gaokun-buildbot)
  在提交`fd67d3549510ae90869cdd1e552bb41d0fb09da3`中的实现一致。该文件在
  `LENOVO.*ThinkPad X13s.*`和`HUAWEI.*MateBook E.*`机型上选择已有的
  `Qualcomm/sc8280xp/LENOVO-X13s.conf`，其余SC8280XP机型继续报告不支持。
- 原仓库以GPL-2.0发布，许可证全文保存在包目录的`LICENSE.gpl2`中并随包安装。

`sc8280xp.conf`依次替换`nixpkgs`自带的不含HUAWEI分支的入口文件。基础树中的其余
配置保持原样；覆盖文件与基础树的兼容性会随`alsa-ucm-conf`版本变化，升级后必须重新
核对UCM引用路径。

## 输出与验证

包输出包含完整的UCM2目录，其中：

```text
Qualcomm/sc8280xp/sc8280xp.conf
Qualcomm/sc8280xp/LENOVO-X13s.conf
share/licenses/alsa-ucm-conf-gaokun3/LICENSE.gpl2
```

安装检查会确认基础入口仍然存在，并逐字节核对替换后的SC8280XP入口配置。构建方式：

```sh
nix build .#alsa-ucm-conf-gaokun3
```

构建检查只能证明文件和目录正确。扬声器、耳机和麦克风仍需在设备上通过实际播放、录音
以及`alsaucm`输出验证。

## 更新

更新基础配置时，同步升级flake锁定的`nixpkgs`。更新机型入口时，同时检查原配置、
许可证文本和当前`alsa-ucm-conf`中的设备配置，并同步修改本文件。
