# patch-nvm-bdaddr

`patch-nvm-bdaddr`从一份只读的QCA WCN6855 NVM输入生成设备专属副本。它不修改
输入文件，也不直接配置内核；何时生成、把文件发布到哪个目录以及何时加载蓝牙驱动由
NixOS profile负责。本工具为本仓库自有实现，采用`GPL-2.0-only`许可。

## 输入与输出

命令接受未压缩的NVM文件、输出路径，以及二选一的地址来源：

```text
patch-nvm-bdaddr --source <NVM输入> --output <NVM输出> --serial-file <DMI序列号>
patch-nvm-bdaddr --source <NVM输入> --output <NVM输出> --bdaddr <蓝牙地址>
```

未指定地址时只使用`--serial-file`，不会自动回退到固定序列号。默认地址从带固定域
前缀的SHA-256摘要生成，并设置单播和本地管理位，因此同一台设备在重启和升级后得到
相同地址，序列号缺失或为已知占位值时则直接失败。

工具扫描QCA NVM的TLV并兼容type 4外层封装，要求其中恰好存在一个`tag_id`为2、
长度为6的BDADDR项。地址以显示形式传给工具，在文件中按其反向字节序保存。输出先
写入同目录临时文件，完成长度和逐字节范围检查后再原子替换，权限固定为`0644`。

## 在NixOS中的使用

`modules/gaokun3.nix`负责解压NixOS固件聚合目录中的NVM，将未压缩输入交给本工具，
并把输出发布到`/run/gaokun3/firmware/qca/wcnhpnv21g.bin`。只有生成成功后，profile
才会把`firmware_class.path`指向该目录并加载`hci_uart`；正常固件仍从`/lib/firmware`
回退查找。如果输入通用名链接到`wcnhpnv21g.bXX`板级变体，profile还会发布同名变体，
防止QCA驱动按board id请求变体时回退到未修补的文件。

profile不会替用户接受`linux-firmware`或`linux-firmware-gaokun3`的许可。用户需要通过
`hardware.firmware`提供包含WCN6855 NVM的固件包；输入缺失时服务失败，`hci_uart`保持
未加载状态。

构建检查使用合成的TLV样本，覆盖缺失、重复、越界和错误的BDADDR字段，以及生成地址
和原子写入。`linux-firmware 20261124`中的`wcnhpnv21g.b9f.zst`已经离线核对：未压缩
文件为6450字节，BDADDR项位于偏移92，原始六字节为`ad 5a 00 00 00 00`。这证明当前
文件的布局和反向字节序假设；上机验证仍应检查冷启动日志中的`hci_qca` setup结果和
`bluetoothctl show`报告的地址，并确认多台设备得到不同地址。

当前固定内核的设备树仍提供固定的`local-bd-address`。只有在`gaokun3/linux`中移除该
属性，或改由启动器为每台设备注入地址后，NVM中的地址才会成为通过HCI生效的唯一来源。
服务也要求该设备树明确选择`wcnhpnv21g.bin`；如果驱动继续根据board id选择带板号的
变体，profile必须与`gaokun3/linux`和设备树同步更新，否则无法在驱动加载前确定文件名。

固件只在QCA驱动初始化时读取。切换NixOS generation不会强制卸载已经运行的
`hci_uart`，新固件应在后续重启中生效。
