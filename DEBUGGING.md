# UNIHIKER M10 内核早期调试 / 输出 / 复位手段

## 1. 串口与早期输出

### USB 不是串口
- 当前板子 USB OTG 枚举为 `0525:a4a2`（`unihiker` 复合 gadget），只配置 RNDIS + ECM，**没有 CDC ACM 串口**。
- BootROM / Maskrom 模式（`2207:330e`）和 vendor U-Boot 的 Rockusb 协议也不是普通串口，不能拿来看内核 printk。
- 当前 rootfs 的 USB gadget 是 `ether.service`/`rc.local` 在用户态通过 configfs 创建的，启动后约 10 秒才出现，早期内核日志看不到。

### 硬件 UART0
- RK3308 UART0 = `0xff0a0000`，Linux 下 `ttyS0`，波特率 `1500000n8`，已作为 console 使用。
- 主机如果接 USB-TTL 到板子 UART0 的 TX/GND 测试点/引脚，就能抓最早的内核日志；当前主机侧没有接任何 USB 串口设备。
- 测试 boot.cmd 已加入：
  `earlycon=uart8250,mmio32,0xff0a0000,1500000n8`
  即使内核 UART 驱动还没 probe，也会通过 earlycon 往 UART0 输出。

### USB ACM / netconsole（后期方案）
- mainline 配置已把 `USB_DWC2`、`USB_CONFIGFS`、`ACM`、`RNDIS`、`ECM` 都设为 built-in。
- 可以用 initramfs 在早期挂载 configfs，创建 ACM gadget 给主机出 `/dev/ttyACMn`，或创建 RNDIS + 配置网络后用 netconsole。
- 这两个只能在用户态 initramfs 运行之后开始输出，不能覆盖最早期的 decompressor/head.S/early init；同时可保留 `console=ttyS0`。
- 屏幕 `tty1` 只有 framebuffer/DRM 起来后才可能显示，不能依赖它看早期挂死。

### ramoops / pstore
- 现有 vendor DTB 已有：
  `ramoops@110000`, `reg = <0x0 0x110000 0x0 0xf0000>`,
  `record-size = <0x30000>`, `console-size = <0xc0000>`
- mainline 自带的 M10 V1.2 DTB 已删除（不适配 V1.6 硬件）；测试只用我们板子的 `rk3308bs-unihikerM10.dtb`，其中已有同样的 ramoops 节点。
- mainline 配置启用了 `PSTORE`、`PSTORE_RAM`、`PSTORE_CONSOLE`、`PSTORE_PMSG`。
- 内核 panic/复位后，日志留在 RAM 的 ramoops 区域；下一次启动如果进入能挂载 pstore 的系统（vendor 6.1 或带 `/sys` 挂载的 initramfs），可从 `/sys/fs/pstore/console-ramoops-0` 读取。注意：如果一直卡在 mainline 循环重启，需要用能正常启动的镜像/initramfs 去读。

## 2. panic / 超时自动复位
- 原厂 boot.cmd 中 `panic=10` 是写死的；当前 `boot/boot.cmd.mainline` 改为：
  - `panic=0`（panic 后不自动重启，日志停在已内置驱动点亮的 LCD 屏幕上便于拍照/排查）
  - `console=tty1 console=ttyS0,1500000n8 loglevel=7`
  - 可通过 `/boot/uEnv.txt` 的 `extraargs=...` 追加 `earlycon=uart8250,mmio32,0xff0a0000,1500000n8 ignore_loglevel initcall_debug init=/bin/sh` 等
- panic 触发后不自动重启（前提是 kernel 走到 panic 而不是死锁/硬挂）。
- 对死锁/硬挂，panic 不会触发，需要 watchdog 或外部复位。

## 3. Watchdog
- 板子上当前有 `/dev/watchdog`、`/dev/watchdog0`；vendor 内核 `dw_wdt ff080000.watchdog: No valid TOPs array specified` 是缺少 `snps,watchdog-tops` 后的 warning，fallback 到 fixed TOPs。
- mainline `dw_wdt` 同样支持该 fallback；DTB 里 `&wdt` 已经是 okay。
- 用户态（systemd 或 initramfs 里的 `/init`）可以尽早打开 `/dev/watchdog` 并持续喂狗；若系统卡死，硬件 watchdog 会复位板子。
- 这只覆盖进入用户态之后的挂死；如果 mainline 在更早阶段硬死（例如 clk/MMC 初始化时死锁），watchdog 还没被 arm，需要 U-Boot 侧提前开 watchdog 或物理复位。
- 当前 vendor U-Boot 的 boot.cmd 没有启动 watchdog；后续可研究 U-Boot 的 `wdt` 命令/环境，但那属于修改启动链，需要保留原厂 boot.scr 备份。

## 4. 主机侧 USB 供电复位能力
- 主机当前板子挂在 **bus 3 端口 1**（`3-1`）。
- 通过 libusb 读取 root hub 的 hub descriptor：
  - `usb3`（板子所在）：`wHubCharacteristics` 低 2 位 = `2`（no power switching）→ **当前端口无法软件切断 VBUS**
  - `usb1`：低 2 位 = `0`（ganged PPPS，支持端口供电切换）
  - `usb7`：低 2 位 = `1`（individual PPPS，支持单端口供电切换）
- 也就是说：
  - 在当前 bus3 端口：只能做 USB 设备逻辑 reset（`USBDEVFS_RESET`），不能真正给板子断电重启；对内核早期挂死无帮助
  - 如果把板子插到 bus7（单端口可切）或 bus1（ganged 可切）对应的物理 USB 口，可以用 hub class 请求 `SET_FEATURE(PORT_POWER)` / `CLEAR_FEATURE(PORT_POWER)` 断电再上电（`uhubctl` 或自己发 control transfer）
  - 主机需确认物理 USB 口与 bus 编号对应关系；另外主板 xHCI root hub 的 ganged switching 是否真正断开 VBUS 也要实测
- 其他主机侧复位：
  - 板子正常运行时可用 SSH `reboot` / `systemctl reboot`
  - vendor 6.1 内核没有 `CONFIG_KEXEC`（`kexec` 不可用），不能安全地 kexec 进 mainline 再自动回退
  - 最终人工恢复：HOME 键进 Maskrom + 主机 `upgrade_tool` 刷回备份 RKFW（`/home/LankeOS/unihiker/rkfw/update.img`）

## 5. 建议的首次 mainline 测试方式
1. 保留原厂 `boot.scr`、原 `/boot` 文件和备份镜像，不做不可逆修改
2. 用 `out/boot.scr`、`out/boot.cmd` + `out/vmlinuz-7.4.0` + DTB + uEnv 临时替换测试启动项；确认主机能看到 UART0（USB-TTL）或至少能通过 ramoops/panic=5 自恢复
3. 若 mainline 早期挂死且没有物理串口/供电切换，只能通过 Maskrom 手工恢复；正式测试前先解决 USB 口 PPPS 或 U-Boot watchdog/fallback


## 6. U-Boot 内存地址坑（首次 mainline 白屏根因）
- UNIHIKER M10 vendor U-Boot RK3308 ARM64 默认布局（`include/configs/rk3308_common.h`）：
  - `scriptaddr=0x00500000`
  - `kernel_addr_r=0x00680000`
  - `fdt_addr_r=0x01f00000`
  - `ramdisk_addr_r=0x04000000`
- 原厂内核 `vmlinuz-6.1.118` 只有 14.5MB，`0x00680000 + 14MB < 0x01f00000`，没有冲突。
- mainline `Image-7.4.0` 是 51MB，加载到 `0x00680000` 后覆盖到约 `0x039b0000`，**包含 `fdt_addr_r=0x01f00000`**。原 boot.cmd 在加载 kernel 之后才加载 DTB 到 `fdt_addr_r`，会把 kernel 中间约 34KB 覆盖掉，导致内核还没出 simplefb/USB gadget 就死掉，表现就是白屏、无 USB 枚举。
- 修复：测试 `boot.cmd.mainline` 在读取 uEnv 后设置 `setenv fdt_addr_r "0x05000000"`（在 ramdisk 0x04000000 之上），DTB 不再覆盖 kernel。
- 另外 U-Boot `CONFIG_SYS_BOOTM_LEN = 64M`，51MB Image 本身在允许范围内；ramdisk 0x04000000 与 kernel 末尾约 0x039b0000 之间还有约 6MB 余量。


## 7. earlycon 风险
- 第一次 mainline 启动 bootargs 中带了 `earlycon=uart8250,mmio32,0xff0a0000,1500000n8`；如果 U-Boot 没打开 UART0 时钟，早期直接 MMIO 访问可能挂死/abort。
- 已从测试 boot.cmd 默认 bootargs 移除 earlycon，改为按需通过 uEnv `extraargs` 加。


## 8. 实测启动与白屏/PyboardUI 根因（已解决）

### 调试 initramfs 拿到完整日志
- 去掉默认 `earlycon`、用 `boot/initramfs-debug-init.c` 内置 USB CDC ACM（`1d6b:0104`，写 `/dev/kmsg` 到 `/dev/ttyGS0`），主机缺 `cdc_acm` 模块时可用 usbfs 直接读 bulk IN `0x81`。
- 证实 mainline 7.4 早已能启动：eMMC、p5 rootfs、USB DWC2/configfs、watchdog、ramoops 全部正常；之前白屏不是早期挂死。

### 白屏根因：LCD 驱动未编入
- vendor DTB：`spi2/spi@ff140000/lcd@0` compatible `ilitek,ili9341`，`reset-gpios`=GPIO44、`dc-gpios`=GPIO46；vendor 内核 `modules.builtin` 包含 `fbtft.ko` + `fb_ili9341.ko`。
- mainline arm64 defconfig 默认 `# CONFIG_FB_TFT is not set`，所以 `/dev/fb0` 不存在、无 fbcon。
- 修复：启用 `SPI_ROCKCHIP=y`、`BACKLIGHT_CLASS_DEVICE=y`、`FB_TFT=y`、`FB_TFT_ILI9341=y`（DTB 直接绑定 SPI 驱动，不需要 mainline 已移除的 `fbtft_device`）。驱动名 `fb_ili9341`，240x320 RGB565 stride 480。
- 2026-12-25 最终改为**内置**（`=y`，不再作模块）：`modules.builtin` 含 `fbtft`/`fb_ili9341`/`backlight`，启动极早出现 `/dev/fb0`，`Console: switching to colour frame buffer device 30x40`，fbcon 在 `tty1` 显示启动日志；rootfs 不再需要 fb_ili9341.ko/fbtft.ko/backlight.ko。initrd 失败信息同时写 `/dev/kmsg`、`/dev/console`、`/dev/tty1` 并延迟 30 秒重启。
- 验证：主机用 ssh 抓 `/dev/fb0` 转 PNG 可看到 PyboardGUI 欢迎界面；`systemctl --failed` 为空。

### PyboardUI 起不来（GPIO 错误两层）
1. 第一层：`/sys/class/gpio/export` 不存在。mainline `CONFIG_GPIO_SYSFS` 在 `EXPERT` 菜单下，必须同时 `CONFIG_EXPERT=y` + `CONFIG_GPIO_SYSFS=y`（`CONFIG_GPIO_SYSFS_LEGACY=y` 自动开启）。
2. 第二层：即便有了 sysfs，PyboardGUI 报 `GPIOError: [Errno 22] Exporting GPIO: Invalid argument`。mainline `drivers/gpio/gpiolib.c` 硬编码 `#define GPIO_DYNAMIC_BASE 512`，gpiochip base 是 512/544/576/608/640；vendor 是 0/32/64/96/128，用户态按全局编号 0.. 写 export 全部 EINVAL。用 `patches/0001-gpiolib-use-0-based-GPIO_DYNAMIC_BASE.patch` 把该宏改为 0 后 gpiochip0..4 = base 0/32/64/96/128，PyboardUI 首启成功（`NRestarts=0`）。

### 主机 SSH 不通：br0 缺 bridge 模块
- mainline defconfig 是 `CONFIG_BRIDGE=m`，但 mainline 模块尚未安装进 rootfs（rootfs 只有 vendor 6.1.118 模块），vendor `usb-rndis-ether.sh` 在 `ip link add br0 type bridge` 处 `set -e` 退出。
- 修复：内核内置 `CONFIG_BRIDGE=y`。之后 `ether.service` 正常创建 br0 10.1.2.3；主机给 USB 网卡加 `10.1.2.2/24` 即可 SSH（注意 flush 主机 ARP/邻居表，br0 MAC 是随机的）。
- 主机如果只看到 `cdc_ether` 而没 `rndis_host` 是正常的：gadget 同时导出 RNDIS config c.2 + ECM config c.1，Linux 选择 ECM。

### 仍缺的驱动（后续）
- 触摸 `nsiway,ns2009`（i2c2@48，vendor 私有驱动 `ns2009.ko`）
- WiFi RTL8723DS SDIO + `sdio-pwrseq`（vendor 外部驱动，`wlan0` 缺失）
- 蓝牙 RTL8723DS H5 UART（vendor `hci_uart`，`bluetoothStart.service` 失败）
- `gpio-leds` blue LED deferred


## 9. UNIHIKER 6.1 内核魔改清单（对照 vendor 仓库）

拉取 `UNIHIKER/kernel` commit `e7327b516424352cfea3feaf4ec5472b1c959cf3`（branch `unhikerM10-6.1.118-product`），自定义提交有三笔：
`c0d24f8` Initial Unihiker M10 support → `90d77de` product deltas → `e7327b5` eMMC/USB/peripheral 调整。

主要魔改：

1. **`drivers/misc/rk3308-gpio-init.c` + `drivers/misc/Makefile` `obj-y +=`**
   - `compatible = "rockchip,rk3308-gpio-init"`，`subsys_initcall` 里 `devm_gpiod_get_optional(dev, "enable", GPIOD_OUT_HIGH)`，把 `enable-gpios` 拉高并建 `/sys/devices/platform/vcc-3v3-out-init/enable` sysfs。
   - 板子 DTB 节点 `vcc-3v3-out-init` 用 `enable-gpios = <&gpio0 20 0>`，就是扩展板 3.3V 上电。**已移植为 `patches/0002`**，启动日志 `rk3308-gpio-init vcc-3v3-out-init: GPIO 20 set to high level during boot`，`enable=1`，`rc.local` 手动 sysfs hack 保持注释。

2. **`drivers/input/touchscreen/ns2009.c` + Kconfig/Makefile**（`CONFIG_TOUCHSCREEN_NS2009=y`）
   - 私有 NS2009 电阻触摸驱动（30ms timer 轮询 I2C 0x48，报 ABS_X/ABS_Y/BTN_TOUCH）。**已移植为 `patches/0003`**，mainline 上 `/dev/input/touchscreen -> event1` 正常。

3. **`drivers/usb/dwc2/gadget.c` / `params.c` / `drivers/usb/gadget/Kconfig`**
   - 给 DWC2 增加从 DT `maximum-speed` 覆盖 gadget 速度的逻辑 + 一堆 info 日志；把 `USB_CONFIGFS_ECM/RNDIS` 的 `select USB_F_*` 改成 `imply` 以便 function 可模块化。
   - 板子 DTB 没有 `maximum-speed`，mainline 7.4 自身已在 `params.c` 读取 `usb_get_maximum_speed`；USB gadget 已经正常，不需要移植。

4. **`rk3308.dtsi` / `rk3308k.dtsi` OPP 魔改**
   - 把 `rk3308bs_cpu0_opp_table` 注释掉、`cpu*/operating-points-v2` 只留 `cpu0_opp_table`，并去掉高温降频限制/启用 1008/1200MHz OPP；这些已经固化在我们的 vendor DTB 里，mainline 直接使用该 DTB，CPUfreq 可用频率 `408/600/816/1008/1200/1296 MHz`。

5. **`arch/arm64/configs/unihikerM10_linux_defconfig` / `rk3308_linux_defconfig`**
   - vendor 专有配置：`CONFIG_TOUCHSCREEN_NS2009`、`CONFIG_RFKILL_RK`、`CONFIG_FB_TFT_ILI9341`、`CONFIG_GPIO_SYSFS`、CPU OPP 等；不属于通用 mainline 配置的项已分别用 mainline 驱动/overlay 替代。

6. **`drivers/tty/serial/8250/8250_dw.c` + `8250_port.c` / `8250_dma.c` Rockchip 补丁**
   - `dw8250_set_termios`：vendor 对 `baud <= 115200` 强制把 UART 时钟设为 24MHz（且 `p->uartclk = rate`），不用 mainline 的 `baud*16`（RK3308 frac divider 低频率不可用）；230400/1152000 用 `baud*16*2`，失败时加 2% 重试。
   - `8250_port.c` / `8250_dma.c` 大量 `#ifdef CONFIG_ARCH_ROCKCHIP` 的 DMA/RX/TX 适配。
   - 实测 mainline 直接跑 UART4 时 8250 DMA 请求成功的 DT `dmas` 通道，但 PL330 下数据停在 tty 输出队列不发出（`TIOCOUTQ>0`、TX 引脚不动、IER 无 THRI）；关闭 DMA 走中断/PIO 后正常。已移植时钟策略并禁用 RK3308 UART DMA（`patches/0005`）。

7. **`net/rfkill/rfkill-bt.c` / `rfkill-wlan.c`（`CONFIG_RFKILL_RK`）**
   - vendor 的 `bluetooth-platdata` 驱动提供 `/sys/class/rfkill/rfkill0/state` 和 `/proc/bluetooth/sleep/btwrite`，功率 GPIO4_11、RTS 脉冲（GPIO4_7 切 `rts_gpio` pinctrl 拉低 100ms 再拉高切回 UART）及 wake 管理；vendor `bluetoothStart.sh` 用 rfkill + `rtk_hciattach` 用户态加载外部 `hci_uart` 驱动。
   - mainline 改用标准 serdev `hci_uart` + `btrtl`（overlay 增加 `bluetooth` 子节点 + `enable-gpios`，内核 H5 自动做上电/RTS 时序和固件下载），`bluetoothStart.sh` 检测到该节点时退出 0（已同步备份 rootfs）。

8. **音频 `rockchip,multicodecs-card`（`sound/soc/rockchip/rockchip_multicodecs.c`） / dummy-codec**
   - vendor 用私有 multicodecs 声卡驱动；vendor DTB 的 acodec 时钟名是 `acodec/mclk_tx/mclk_rx`、reset 名 `acodec-reset`，与 mainline `rk3308-codec` 期望的 `hclk/codec` 不一致。
   - mainline 用 `patches/0004` 做时钟/复位名回退，overlay 用标准 `simple-audio-card` 绑定 `i2s_8ch_2` + `acodec`，无需移植 1000 行 vendor multicodecs。

9. **其他**
   - `arch/arm64/boot/dts/rockchip/rk3308bs-unihikerM10*.dts` 的设备树配置（本仓库直接使用其编译好的 vendor DTB，不再构建 mainline V1.2 DTS）。
   - `build.sh` prebuilts 路径修改，仅影响 vendor 构建脚本。
   - `rk3308bs-pinctrl.dtsi` / pcfg 中 `drive-strength-s = <6>` 在 mainline rk3308 驱动无对应 mA 项，已用 `patches/0006` 回退到最近支持值（sdio 不再报 `pin_config_set op failed for pin 128`）。

### 实测定位的 mainline 适配问题

- **UART4 无响应根因 1**：mainline `dw8250_set_termios` 把 baudclk 设成 `baud*16` 走 frac，RK3308 vendor 需要 <=115200 时 24MHz + 整数分频。已按 vendor 代码移植。
- **UART4 无响应根因 2**：mainline 8250 使用 DT `dmas`（PL330）时 TX/RX 队列卡死（`TIOCOUTQ` 不清零，TX 引脚不翻转）。禁用 RK3308 UART DMA 后 H5 同步、`rtk_hciattach`、mainline H5 全部正常。
- **BT 固件/配置**：vendor rootfs 的 `/lib/firmware/rtlbt/rtl8723d_*` 改名成 `rtl_bt/rtl8723ds_*.bin` 也能下载，但会把 BD_ADDR 解析成 `03:87:20:20:20:20`；换成官方 linux-firmware `rtl8723ds_fw.bin` + `rtl8723ds_config.bin` 后地址正确 `00:E0:4C:23:99:87`、HCI 4.2。
- **rootfs 模块**：历史阶段曾把 `BACKLIGHT_CLASS_DEVICE/FB_TFT/FB_TFT_ILI9341` 改回 `=m` 验证 udev 自动加载；2026-12-25 为排查启动循环/在屏幕看日志，最终改回 `=y` 内置发布，`BRIDGE` 保持 `=m`。`modules-7.4.0.tar.gz` 安装到 rootfs `/lib/modules/7.4.0` 并 depmod，udev/`ip link` 等模块加载正常。
- **merged-usr 坑（白屏重启循环真凶）**：backup rootfs 的 `/lib -> usr/lib` 符号链接曾被解压内核 deb 时的 `lib/...` 目录项替换成普通目录，`/lib/ld-linux-aarch64.so.1` 消失，initrd `exec /sbin/init` 返回 ENOENT → sleep 10 自动重启、白屏无 USB。修复后 `/lib` 恢复 symlink（`modules`/`firmware` 合并进 `usr/lib`），`dpkg --root=... --verify unihiker-kernel-7.4.0` 退出码 0。
- **regulatory.db**：Debian 签名不被 mainline 内核 keyring 信任，切到 `/lib/firmware/regulatory.db-upstream` 后不再报 malformed。
- **pinpong_linux_module**：最初只有 vendor 预编译 6.1 `.ko`；已反编译重建源码并适配 7.4，作为 `pinpong-module/` submodule 随内核构建，安装到 `/lib/modules/7.4.0/updates/pinpong_linux_module.ko`；`anaysis.py` 按 `uname -r` 从内核模块路径加载，旧 4.4/6.1 模块已删除。

## 10. 尾项修复与 MAC 说明

- **WiFi MAC 不能硬编码**：首版曾在 overlay 里写死 `00:e0:4c:9a:2e:df`（来自 `/etc/rk3308bs/usb-ether-mac.conf`，实际是早先某次启动的随机值）。重新对比 vendor 6.1 发现：
  - 芯片 phy efuse 无效：vendor 驱动日志 `ERROR invalid phy efuse ... will use driver default!!`；
  - vendor 驱动首次启动随机生成 MAC 并持久化到 `/data/wifimac.txt`（当前板为 `00:e0:4c:7E:5A:AC`，与每块板/每次镜像无关；`/etc/rk3308bs/usb-ether-mac.conf` 是另一个旧随机值）；
  - 因此每块 UNIHIKER 的 MAC 都不一样，不能在通用 overlay/镜像里写死。
  - 已从 overlay 移除 `mac-address`，改为 rootfs 的 `/usr/local/sbin/set-unihiker-wifi-mac.sh` + `/etc/udev/rules.d/70-unihiker-wifi-mac.rules`：仅 mainline（DTB 含 `serial@ff0e0000/bluetooth`）生效，读 `/data/wifimac.txt` 设置 `wlan0` MAC；文件不存在则用 `/dev/urandom` 生成 `02:` 开头的本地管理 MAC 并持久化。已同步到 backup rootfs。
  - 注意：`rtw88` 在 probe 时因 efuse 无效仍会先打印一条 `failed to get valid MAC address, using random`，随后 udev 规则把最终 MAC 改成持久值；`ip link` 看到的最终 MAC 稳定（当前板 `00:e0:4c:7e:5a:ac`）。
- **vccio-sd gpio-regulator probe -ENOMEM**：vendor DTB 的 `/vccio-sd` 是 `compatible = "regulator-gpio"`，但完全没有 `gpios` 属性（只有 `states`）；mainline `gpio-regulator` 对 0 GPIO 的节点在 `devm_kzalloc_objs` 处返回 -ENOMEM。M10 不使用 SD 卡，overlay 将该节点改成 `regulator-fixed` 3.3V，probe 报错消失。

## 11. 删 6.1 / 包管理 / 精简配置 / 删除 /etc/rk3308bs

- 板子已 purge `unihiker-kernel-6.1.118`，删除 `/boot` 中所有 6.1 文件、`.bak`/`.mainline` 备份和 `/lib/modules/6.1.118`；`/boot` 只保留 7.4 的启动文件，`/lib/modules` 只有 7.4.0；`apt-mark showhold` 为 `unihiker-kernel-7.4.0`。
- `/etc/rk3308bs` 已删除；vendor `usb-rndis-ether.sh` 的 `MAC_CONF` 改为 `/data/usb-ether-mac.conf`，原 `usb-ether-mac.conf` 迁移到 `/data`（backup rootfs 同步脚本并删除 `/etc/rk3308bs`）。
- 打包工作流：`build-in-container.sh` 生成 `/usr/lib/unihiker-kernel/7.4.0/boot/` 下的启动 payload + `/lib/modules/7.4.0` + firmware + udev/modules-load 配置，打成 `unihiker-kernel-7.4.0_7.4.0-1+unihiker0.6.0_arm64.deb`。
  - **vfat `/boot` 问题**：dpkg 直接拥有 `/boot` 文件时，升级会尝试在 vfat 上做 symlink 备份并报 `不允许的操作`；改为包内不直接放 `/boot` 文件，`postinst` 用 `cp` 从 ext4 `/usr/lib/unihiker-kernel/.../boot` 复制到 `/boot`，`postrm` 清理。重新 `dpkg -i` 已验证成功。
  - **板子内存问题**：xz/zstd 高压缩比 deb 在 512M 内存板子上解压会把 `dpkg-deb` OOM kill；改用 `dpkg-deb -Zgzip`，deb 7.2M，安装稳定。
  - 注意 `dpkg -i` 之后 `apt-mark hold` 会被清除，升级后需重新 `apt-mark hold unihiker-kernel-7.4.0`。
- 精简配置：之前直接用 `arch/arm64/configs/defconfig`，把 Tegra124/K1、Qualcomm、Exynos、MediaTek 等所有 ARM64 平台都编进去了（Image 51M、deb 38M、~1600 模块）。改为用 vendor `unihikerM10_linux_defconfig` 经 mainline Kconfig 工具解析 + `savedefconfig` 生成 `configs/unihikerM10_mainline_defconfig`；构建脚本不再用 `scripts/config` 手工改 `.config`。结果 Image 15M、deb 7.2M、44 个模块，`CONFIG_ARCH_TEGRA` 等关闭；日志里的 `AR drivers/*/tegra/built-in.a` 只是 Kbuild 对空目录生成空归档，没有 Tegra 代码编译。
