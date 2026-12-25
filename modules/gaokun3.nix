{
  lib,
  pkgs,
  ...
}:
let
  firmwareOverride = "/run/gaokun3/firmware";
  nvmSource = "/run/current-system/firmware/qca/wcnhpnv21g.bin";

  prepareBluetoothNvm = pkgs.writeShellApplication {
    name = "gaokun3-prepare-bluetooth-nvm";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.xz
      pkgs.zstd
    ];
    text = ''
      set -euo pipefail

      install -d -m0755 /run/gaokun3
      staging="$(mktemp -d /run/gaokun3/nvm.XXXXXX)"
      trap 'rm -rf -- "$staging"' EXIT

      source_nvm="${nvmSource}"
      staged_nvm="$staging/wcnhpnv21g.bin"
      output_nvm="${firmwareOverride}/qca/wcnhpnv21g.bin"

      # 同一启动周期内重复运行服务时，避免源固件缺失后继续沿用过期的覆盖文件。
      rm -f -- "${firmwareOverride}"/qca/wcnhpnv21g.*

      if [[ -f "$source_nvm" ]]; then
        cp -L -- "$source_nvm" "$staged_nvm"
        resolved_nvm="$(readlink -f -- "$source_nvm")"
      elif [[ -f "$source_nvm.zst" ]]; then
        # NixOS固件压缩后的名字仍可能是指向具体厂商变体的符号链接；zstd默认
        # 拒绝符号链接，因此先解析并展开目标。
        resolved_nvm="$(readlink -f -- "$source_nvm.zst")"
        zstd --decompress --stdout -- "$resolved_nvm" > "$staged_nvm"
      elif [[ -f "$source_nvm.xz" ]]; then
        resolved_nvm="$(readlink -f -- "$source_nvm.xz")"
        xz --decompress --stdout -- "$resolved_nvm" > "$staged_nvm"
      else
        echo "QCA WCN6855 NVM firmware is unavailable" >&2
        exit 1
      fi

      ${lib.getExe pkgs.patch-nvm-bdaddr} \
        --source "$staged_nvm" \
        --output "$output_nvm" \
        --serial-file /sys/class/dmi/id/product_serial

      # 通用名可能是指向板级变体的符号链接。驱动按board id请求变体名时，
      # 同时发布补丁文件可以避免请求回退到只读store。
      resolved_name="$(basename -- "$resolved_nvm")"
      variant_name="''${resolved_name%.zst}"
      if [[ "$variant_name" =~ ^wcnhpnv21g\.b[0-9a-f]+$ ]]; then
        ln -f -- "$output_nvm" "${firmwareOverride}/qca/$variant_name"
      fi
    '';
  };

  loadBluetoothDriver = pkgs.writeShellApplication {
    name = "gaokun3-load-hci-uart";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.kmod
    ];
    text = ''
      set -euo pipefail

      if [[ -e /sys/module/hci_uart ]]; then
        echo "hci_uart was loaded before the Bluetooth NVM was ready" >&2
        exit 1
      fi

      if [[ ! -s ${lib.escapeShellArg (firmwareOverride + "/qca/wcnhpnv21g.bin")} ]]; then
        echo "patched Bluetooth NVM is unavailable" >&2
        exit 1
      fi

      # firmware_class.path是单个目录，覆盖目录未命中时内核会继续回退到
      # /lib/firmware。缺少标准目录会令音频和Wi-Fi固件一并无法加载。
      if [[ ! -d /lib/firmware ]]; then
        echo "/lib/firmware is missing; refusing to replace the firmware search path" >&2
        exit 1
      fi

      firmware_parameter=/sys/module/firmware_class/parameters/path
      if [[ ! -w "$firmware_parameter" ]]; then
        echo "firmware_class.path is unavailable" >&2
        exit 1
      fi

      printf '%s' ${lib.escapeShellArg firmwareOverride} > "$firmware_parameter"
      modprobe hci_uart
    '';
  };
in
{
  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_gaokun3;

  hardware.deviceTree.enable = true;
  hardware.deviceTree.name = lib.mkDefault "qcom/sc8280xp-huawei-gaokun3.dtb";

  # QCA初始化会在hci_uart探测时同步请求NVM。udev自动加载模块时，用户态服务
  # 来不及先完成逐机地址生成，所以由下面的服务在NVM就绪后显式加载。
  boot.blacklistedKernelModules = lib.mkDefault [ "hci_uart" ];

  # 设备树的local-bd-address会在NVM之后参与HCI地址设置，本profile不修改上游DTB。
  # 板级支持必须移除固定地址，或者由启动器为每台设备注入地址。
  systemd.tmpfiles.rules = [
    "L+ /lib/firmware - - - - /run/current-system/firmware"
  ];

  systemd.services.patch-nvm-bdaddr = {
    description = "Prepare the device-specific QCA Bluetooth NVM";
    wantedBy = [ "multi-user.target" ];
    after = [
      "local-fs.target"
      "systemd-tmpfiles-setup.service"
    ];
    before = [
      "gaokun3-load-hci-uart.service"
      "bluetooth.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe prepareBluetoothNvm;
    };
  };

  systemd.services.gaokun3-load-hci-uart = {
    description = "Load the QCA Bluetooth driver after NVM preparation";
    wantedBy = [ "multi-user.target" ];
    requires = [ "patch-nvm-bdaddr.service" ];
    after = [
      "local-fs.target"
      "systemd-tmpfiles-setup.service"
      "patch-nvm-bdaddr.service"
    ];
    before = [ "bluetooth.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = lib.getExe loadBluetoothDriver;
    };
  };
}
