# audioreach-topology-gaokun3

从linux-firmware提供的SC8280XP拓扑中取出Gaokun3所需的AudioReach拓扑，并安装到
设备树要求的固件路径。

## 来源与许可

包固定使用linux-firmware标签`20261124`中的
`qcom/sc8280xp/LENOVO/21BX/audioreach-tplg.bin`。该文件是上游为SC8280XP平台维护的
AudioReach拓扑，本包只将其安装到Gaokun3路径并创建兼容链接，不修改内容。

拓扑SHA-256为
`373447400aeb19df45591cd3ad52fa58bf898e6bb05892d46ecf15c9f18fd9a6`。
linux-firmware在`WHENCE`和`LICENSES/LICENCE.linaro`中将其声明为可再分发的Linaro
BSD-3-Clause内容，本包因此使用`bsd3`许可，不依赖或输出unfree固件。

该版本的拓扑提供：

- `MultiMedia1`和`MultiMedia2`用于扬声器与耳机播放；
- `MultiMedia3`和`MultiMedia4`用于录音；
- 独立的`MultiMedia5`和`MultiMedia6`用于两个DisplayPort输出；
- 对应的AudioReach Mixer、控制项和DSP处理图路由。

拓扑与内核AudioReach接口、设备树中的DisplayPort DAI以及UCM配置存在版本关系。
升级linux-firmware标签时，需要同步核对内核和UCM，并在设备上验证扬声器、耳机、
麦克风和USB-C DisplayPort，不能只依据构建成功判断兼容性。

## 输出与验证

包安装以下两个条目：

```text
lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/audioreach-tplg.bin
lib/firmware/qcom/sc8280xp/SC8280XP-HUAWEI-GAOKUN3-tplg.bin
```

第二个条目是指向`HUAWEI/gaokun3/audioreach-tplg.bin`的相对符号链接，必须保持链接
形式。构建检查会验证文件内容、链接目标和许可文本：

```sh
nix build .#audioreach-topology-gaokun3
```

更新拓扑时，将`default.nix`中的linux-firmware标签、拓扑哈希和许可文本哈希一起更新，
并同步修改本文记录。
