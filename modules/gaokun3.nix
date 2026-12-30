{
  config,
  lib,
  pkgs,
  ...
}:
let
  firmwareOverride = "/run/gaokun3/firmware";
  nvmSource = "/run/current-system/firmware/qca/wcnhpnv21g.bin";

  # 环境光与加速度计挂在SLPI协处理器上，由用户态hexagonrpcd提供配置文件，
  # 再经libssc与iio-sensor-proxy桥接到D-Bus。整条链路随标准选项
  # hardware.sensor.iio.enable开启或关闭。
  sensorsEnabled = config.hardware.sensor.iio.enable;
  sensorRoot = "${pkgs.linux-firmware-gaokun3}/share/gaokun3/hexagonrpcd-root";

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

      firmware_parameter=/sys/module/firmware_class/parameters/path
      patched_nvm=${lib.escapeShellArg (firmwareOverride + "/qca/wcnhpnv21g.bin")}

      if [[ -e /sys/module/hci_uart ]]; then
        # 运行中执行nixos-rebuild switch从旧代切入，或手动重新启动本服务时，
        # 如果已使用修补后的固件路径完成加载，保持现状并返回成功；
        # 仅当hci_uart在固件路径就绪前已被提前加载时报错。
        if [[ -r "$firmware_parameter" ]] \
          && [[ "$(<"$firmware_parameter")" == ${lib.escapeShellArg firmwareOverride} ]] \
          && [[ -s "$patched_nvm" ]]; then
          echo "hci_uart is already loaded with the patched Bluetooth NVM; skipping reload"
          exit 0
        fi
        echo "hci_uart was loaded before the Bluetooth NVM was ready" >&2
        exit 1
      fi

      if [[ ! -s "$patched_nvm" ]]; then
        echo "patched Bluetooth NVM is unavailable" >&2
        exit 1
      fi

      # firmware_class.path是单个目录，覆盖目录未命中时内核会继续回退到
      # /lib/firmware。缺少标准目录会令音频和Wi-Fi固件一并无法加载。
      if [[ ! -d /lib/firmware ]]; then
        echo "/lib/firmware is missing; refusing to replace the firmware search path" >&2
        exit 1
      fi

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

  # fw_devlink 超时用于在 GMU 没有对应驱动时结束 GCC/GPUCC 的
  # sync_state 等待；efi=noruntime 不会关闭
  # qcom_scm 的 efivar 通道，因此还要禁用 efi_pstore，避免崩溃日志写满 NVRAM。
  # desktop flavor 不提供 msm.fw_handoff 接口，不传 Android 的该参数；
  # earlycon=efifb 则会导致该机启动卡死。
  boot.kernelParams = [
    "console=tty0"
    "iommu.passthrough=0"
    "iommu.strict=0"
    "printk.devkmsg=on"
    "deferred_probe_timeout=10"
    "fw_devlink.sync_state=timeout"
    "clk_ignore_unused"
    "pd_ignore_unused"
    "arm64.nopauth"
    "efi=noruntime"
    "efi_pstore.pstore_disable=1"
    "fbcon=rotate:1"
    "usbhid.quirks=0x12d1:0x10b8:0x21000000"
    "himax_hx83121a_spi.disable_pressure=0"
    "snd_usb_audio.index=-2,-2,-2,-2"
  ];

  # WCN6855 通过 MHI 枚举。显式加载 PCI 电源控制和 ath11k，避免安装器或
  # 已安装系统中只有驱动文件却暂时看不到 wlan 设备。
  boot.kernelModules = [
    "pwrseq-qcom-wcn"
    "pci-pwrctrl-pwrseq"
    "ath11k_pci"
    "lpasscc_sc8280xp"
    "snd-soc-sc8280xp"
  ]
  # fastrpc在SLPI启动后才创建/dev/fastrpc-sdsp，显式加载以保证节点尽早出现。
  ++ lib.optionals sensorsEnabled [ "fastrpc" ];

  # NixOS 的通用 initrd 模块集合包含本内核未提供的 PCI EHCI/OHCI/UHCI
  # 驱动，systemd initrd 的 TPM2 默认配置还会加入 tpm-tis 和 tpm-crb。
  # gaokun3 内核不提供这些驱动；NVMe、DWC3、xHCI 和 USB 键盘能力已有
  # 内建支持。
  # 保留内建设备，只声明启动阶段实际需要的可选驱动。
  boot.initrd.includeDefaultModules = lib.mkDefault false;
  boot.initrd.systemd.tpm2.enable = lib.mkDefault false;
  boot.initrd.availableKernelModules = [
    "hid_generic"
    "nvme"
    "phy-qcom-snps-femto-v2"
    "sd_mod"
    "uas"
    "usb-storage"
    "usbhid"
    "xhci_hcd"
  ];

  # PCIe host controller 在 initrd 之前就会开始探测，并在 10 秒 deferred
  # probe 窗口后放弃。WCN6855 的 pwrseq 必须在这个窗口内绑定，才能为
  # pcie4 上的 Wi-Fi 设备供电；只放到 stage 2 的 modules-load 已经太晚。
  boot.initrd.kernelModules = [
    "pwrseq-qcom-wcn"
    "pci-pwrctrl-pwrseq"
  ];

  # ath11k 的异步 probe 会同步 request_module(QRTR)。先加载 QRTR 和 WCN6855
  # 的供电/复位驱动，避免模块加载链被反向依赖卡住或 regulator 永远 defer。
  boot.extraModprobeConfig = ''
    softdep pci-pwrctrl-pwrseq pre: pwrseq-qcom-wcn
    softdep ath11k_pci pre: qrtr pwrseq-qcom-wcn pci-pwrctrl-pwrseq
    softdep pinctrl_sc8280xp_lpass_lpi pre: lpasscc_sc8280xp
  '';

  # WCN6855 通用固件来自 linux-firmware，机型文件由独立固件包提供。
  hardware.enableRedistributableFirmware = lib.mkDefault true;
  hardware.firmware = lib.mkBefore [
    pkgs.audioreach-topology-gaokun3
    pkgs.linux-firmware-gaokun3
  ];

  # 自动亮度与自动旋转：默认开启标准的iio-sensor-proxy支持，并换用链接
  # libssc-gaokun3的构建（附带SSC加速度计udev规则）。用户设置
  # hardware.sensor.iio.enable = false即可关闭整条SLPI传感器链路。
  # 内核态qcom_pd_mapper与QRTR名称服务已覆盖SC8280XP，无需用户态pd-mapper。
  hardware.sensor.iio.enable = lib.mkDefault true;
  hardware.sensor.iio.package = lib.mkDefault pkgs.iio-sensor-proxy-gaokun3;

  users.users.fastrpc = lib.mkIf sensorsEnabled {
    isSystemUser = true;
    group = "fastrpc";
    description = "Hexagon FastRPC file server";
  };
  users.groups.fastrpc = lib.mkIf sensorsEnabled { };

  services.udev.extraRules = lib.mkIf sensorsEnabled ''
    SUBSYSTEM=="misc", KERNEL=="fastrpc-*", OWNER="fastrpc", GROUP="fastrpc", MODE="0660"
  '';

  # 板载扬声器和编解码器使用 gaokun3 专用 UCM2 配置。
  environment.sessionVariables.ALSA_CONFIG_UCM2 = "${pkgs.alsa-ucm-conf-gaokun3}";

  # 优先匹配高通CAMSS/IFE硬件ISP管线，匹配不到时回退软件ISP。
  environment.etc."libcamera/configuration.yaml".text = lib.mkDefault ''
    version: 1
    configuration:
      pipelines_match_list:
        - qcom-ife
        - simple
  '';

  # PipeWire与WirePlumber默认使用链接libcamera-gaokun3的构建，避免覆写全局
  # pkgs.libcamera/pkgs.pipewire导致桌面软件失去二进制缓存。
  services.pipewire.package = lib.mkDefault pkgs.pipewire-gaokun3;
  services.pipewire.wireplumber.package = lib.mkDefault pkgs.wireplumber-gaokun3;

  hardware.deviceTree.enable = true;
  hardware.deviceTree.name = lib.mkDefault "qcom/sc8280xp-huawei-gaokun3.dtb";
  hardware.deviceTree.filter = lib.mkDefault "sc8280xp-huawei-gaokun3*.dtb";

  # 该机型上报 qmi-chip-id=18，但通用 linux-firmware 的 HW_GK3 board
  # 数据只覆盖 chip-id=2；chip-id=18 对应的板级数据名为 NTM_TW220。
  # 固定内核树中的 DTB 仍填写 HW_GK3，因此在 DTB 打包阶段修正。该 workaround
  # 应最终并入 gaokun3/linux 的板级设备树。
  hardware.deviceTree.overlays = [
    {
      name = "gaokun3-wcn6855-board-variant";
      dtsText = ''
        /dts-v1/;
        /plugin/;

        / {
          compatible = "huawei,gaokun3";

          fragment@0 {
            target-path = "/soc@0/pcie@1c00000/pcie@0/wifi@0";
            __overlay__ {
              qcom,calibration-variant = "NTM_TW220";
            };
          };
        };
      '';
    }
  ];

  # QCA初始化会在hci_uart探测时同步请求NVM。udev自动加载模块时，用户态服务
  # 来不及先完成逐机地址生成，所以由下面的服务在NVM就绪后显式加载。
  boot.blacklistedKernelModules = lib.mkDefault [ "hci_uart" ];

  # 设备树的local-bd-address会在NVM之后参与HCI地址设置，本profile不修改上游DTB。
  # 板级支持必须移除固定地址，或者由启动器为每台设备注入地址。
  systemd.tmpfiles.rules = [
    "L+ /lib/firmware - - - - /run/current-system/firmware"
  ]
  ++ lib.optionals config.services.fprintd.enable [
    # 内核qcom_qseecom_fpcmd使用kernel_read_file_from_path()读取默认路径，
    # 不经过request_firmware()也不解压.zst，因此直接链接到未压缩的固件包文件。
    "d /vendor 0755 root root -"
    "d /vendor/firmware 0755 root root -"
    "L+ /vendor/firmware/fingerpr.mbn - - - - ${pkgs.linux-firmware-gaokun3}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/fingerpr.mbn"
    "L+ /vendor/firmware/gaokun3-goodix-cfg.bin - - - - ${pkgs.linux-firmware-gaokun3}/lib/firmware/qcom/sc8280xp/HUAWEI/gaokun3/gaokun3-goodix-cfg.bin"
  ];

  systemd.services = lib.mkMerge [
    {
      # QCA蓝牙NVM仅在驱动初始化时生效，switch期间不卸载也不重启已加载的hci_uart。
      # 两个oneshot服务需要RemainAfterExit保持active，否则switch-to-configuration
      # 启动multi-user.target时会再次拉起它们；同时关闭restartIfChanged，避免单元
      # 定义变更时在运行中触发停止和重跑。
      patch-nvm-bdaddr = {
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
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = lib.getExe prepareBluetoothNvm;
        };
      };

      gaokun3-load-hci-uart = {
        description = "Load the QCA Bluetooth driver after NVM preparation";
        wantedBy = [ "multi-user.target" ];
        requires = [ "patch-nvm-bdaddr.service" ];
        after = [
          "local-fs.target"
          "systemd-tmpfiles-setup.service"
          "patch-nvm-bdaddr.service"
        ];
        before = [ "bluetooth.service" ];
        restartIfChanged = false;
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = lib.getExe loadBluetoothDriver;
        };
      };
    }

    # hexagonrpcd以只读方式向SLPI提供传感器注册表、SoC标识和RSCS.bin。数据根目录
    # 位于不可变的store中，服务因此无需可写状态目录。fastrpc节点在SLPI启动后才
    # 出现，启动失败时由Restart重试。
    # 与patch-nvm-bdaddr/gaokun3-load-hci-uart一致，关闭restartIfChanged并标记
    # X-OnlyManualStart：已运行时switch不中断SLPI FastRPC反向隧道，从无传感器旧代
    # 首次switch时也不会在udev尚未给/dev/fastrpc-sdsp赋权前拉起服务导致退出4；
    # 正常开机仍由multi-user.target自动启动。
    (lib.mkIf sensorsEnabled {
      hexagonrpcd = {
        description = "Hexagon DSP FastRPC file server for the SLPI sensors";
        wantedBy = [ "multi-user.target" ];
        after = [ "local-fs.target" ];
        before = [
          "iio-sensor-proxy.service"
          "shutdown.target"
        ];
        conflicts = [ "shutdown.target" ];
        restartIfChanged = false;
        unitConfig.X-OnlyManualStart = true;
        serviceConfig = {
          Type = "simple";
          User = "fastrpc";
          Group = "fastrpc";
          ExecStart = "${lib.getExe pkgs.hexagonrpc-gaokun3} -f /dev/fastrpc-sdsp -d sdsp -s -R ${sensorRoot}";
          Restart = "on-failure";
          RestartSec = 5;
          NoNewPrivileges = true;
          PrivateTmp = true;
          ProtectSystem = "strict";
          ProtectHome = true;
          DevicePolicy = "closed";
          DeviceAllow = [ "/dev/fastrpc-sdsp rw" ];
        };
      };

      # 冷启动时SLPI注册物理传感器可能耗时约1分钟，延长Type=dbus服务的启动超时，
      # 避免iio-sensor-proxy在完成传感器发现并声明D-Bus名称前被systemd超时终止。
      iio-sensor-proxy.serviceConfig.TimeoutStartSec = lib.mkDefault 120;
    })

    # gaokun3_fpcmd在libfprint中注册为虚拟设备，需要FP_GAOKUN3_FPCMD触发发现；
    # 同时放行指纹设备节点与TLMM GPIO控制器（f100000.pinctrl）供驱动控制。
    # 默认不启用services.fprintd，用户启用后自动生效。
    (lib.mkIf config.services.fprintd.enable {
      fprintd = {
        environment.FP_GAOKUN3_FPCMD = lib.mkDefault "/dev/gaokun3_fpcmd";
        serviceConfig.DeviceAllow = [
          "/dev/gaokun3_fpcmd rw"
          "/dev/gpiochip4 rw"
        ];
      };
    })
  ];
}
