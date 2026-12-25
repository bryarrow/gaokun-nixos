{ lib, pins }:
let
  # nixpkgs 通用配置的优先级是 100。使用 90 可以覆盖它，同时为
  # lib.mkForce（50）保留用户的覆盖空间。
  override = lib.mkOverride 90;

  # gaokun3_defconfig 不使用这些子系统，因而通用配置要求的符号在 Kconfig
  # 中不可达。标记为可选后仍保留其他符号的严格检查。
  unreachableOff = override (lib.kernel.option lib.kernel.no);
  unreachableOptions = [
    "ACPI_APEI_PCIEAER"
    "ACPI_DEBUG"
    "ACPI_HOTPLUG_CPU"
    "ACPI_HOTPLUG_MEMORY"
    "CHROMEOS_TBMC"
    "DRM_AMD_ISP"
    "DRM_VC4_HDMI_CEC"
    "FSL_MC_UAPI_SUPPORT"
    "HOTPLUG_PCI_ACPI"
    "HOTPLUG_PCI_PCIE"
    "IMA"
    "INTEGRITY_ASYMMETRIC_KEYS"
    "INTEGRITY_CA_MACHINE_KEYRING"
    "INTEGRITY_CA_MACHINE_KEYRING_MAX"
    "INTEGRITY_MACHINE_KEYRING"
    "INTEGRITY_PLATFORM_KEYRING"
    "INTEGRITY_SIGNATURE"
    "MOUSE_ELAN_I2C_SMBUS"
    "MOUSE_PS2_ELANTECH"
    "MT798X_WMAC"
    "NET_VENDOR_MEDIATEK"
    "PINCTRL_AMD"
    "ROCKCHIP_DW_HDMI_QP"
    "ROCKCHIP_DW_MIPI_DSI2"
    "RT2800USB_RT53XX"
    "RT2800USB_RT55XX"
    "RTW88"
    "RTW88_8822BE"
    "RTW88_8822CE"
    "SND_AC97_POWER_SAVE"
    "SUN8I_DE2_CCU"
    "USB_XHCI_TEGRA"
  ];
in
{
  # modDirVersion 由固定版本和 pins.localVersion 拼接。这里显式设置同名
  # LOCALVERSION，避免上游 defconfig 变化后内核模块目录与 Nix 包元数据不一致。
  LOCALVERSION = lib.kernel.freeform pins.localVersion;

  # 通用配置要求 NVME_AUTH=m，但 NVME_HOST_AUTH=y 和 NVME_TARGET_AUTH=y
  # 会把隐藏的 NVME_AUTH 提升为 y；显式记录实际值，避免 Kconfig 冲突。
  NVME_AUTH = override lib.kernel.yes;

  # gaokun3 profile在QCA NVM就绪后才显式加载hci_uart。若是内置驱动，内核会
  # 在用户态服务运行前探测设备，无法通过阻止自动加载来消除顺序竞态。
  BT_HCIUART = override lib.kernel.module;

  # 代码树明确关闭 integrity，这里固定该选择。
  INTEGRITY = override lib.kernel.no;

  # AC97 已关闭，保留这个失去依赖的整数选项默认值。
  SND_AC97_POWER_SAVE_DEFAULT = override (lib.kernel.option (lib.kernel.freeform "0"));
}
// lib.genAttrs unreachableOptions (_: unreachableOff)
