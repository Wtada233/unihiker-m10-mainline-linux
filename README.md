# UNIHIKER M10 mainline 7.4 内核构建工作流

用 mainline Linux v7.4（commit `87b69755cfd30f028f8f8822a7f1ea88036f7d88`）为 RK3308BS / UNIHIKER M10 V1.6 构建内核并打成 Debian 包 `unihiker-kernel-7.4.0`，板子上直接 `dpkg -i` / `apt-mark hold` 管理，不再手动 scp `/boot` 和 `/lib/modules` 文件。

当前板子状态（已实测）：

- 系统只保留 mainline `7.4.0`：原 vendor `unihiker-kernel-6.1.118` 已 purge，`/boot` 只剩 7.4 的启动文件和 dtb/overlay，`/lib/modules` 只有 `7.4.0`（backup rootfs 的 6.1.118 残留已删，dpkg 记录已对齐新包）；`apt-mark showhold` 只有 `unihiker-kernel-7.4.0`。
- `/etc/rk3308bs` 已删除；vendor `usb-rndis-ether.sh` 的 USB MAC 持久化路径改为 `/data/usb-ether-mac.conf`（backup rootfs 也已同步脚本并删除 `/etc/rk3308bs`）。
- backup rootfs 已按审查结果清理：purge `rockchip-overlay` 与 9 个 `rc` 残留包、删除无主 `/etc/initramfs/post-update.d/update-uenv` 和 `/etc/kernel/cmdline`、`regulatory.db` 切到上游版本（`update-alternatives` 手动模式），`/etc/modules` 移除 `fbtft_device`，`maint` hold `unihiker-kernel-7.4.0`；内核包新增 `/boot/config-7.4.0`，postinst 保留已有 `extraargs=`。
- **内核已精简为 UNIHIKER/RK3308 专用配置**：配置以 vendor 的 `unihikerM10_linux_defconfig` 为底，用 mainline 7.4 的 Kconfig 工具解析依赖后，再用 `savedefconfig` 导出 `configs/unihikerM10_mainline_defconfig`（315 行）；构建脚本用 `make unihikerM10_mainline_defconfig`，不再手工改 `.config`。
  - `CONFIG_ARCH_TEGRA` 等其它 ARM64 平台全部关闭；构建日志里只有空目录归档 `AR drivers/*/tegra/built-in.a`，没有 Tegra 代码编译。
  - Image 从 51M 降到 **15M**，deb 从 38M 降到 **7.2M**，内核模块从 ~1600 个降到 **37 个 `.ko`**（含随内核包构建并安装到 `/lib/modules/7.4.0/updates/` 的 pinpong 模块）。
  - 屏幕驱动 `BACKLIGHT_CLASS_DEVICE=y`、`FB_TFT=y`、`FB_TFT_ILI9341=y` 编入内核（`modules.builtin` 包含 fbtft/fb_ili9341/backlight），启动早期即出现 `/dev/fb0` + fbcon `tty1` 日志；`boot.cmd` 用 `panic=0` 保留 panic 输出，initrd 失败信息写 `/dev/kmsg` 和 `/dev/tty1` 并延迟 30 秒重启。
  - `CONFIG_IKCONFIG=y`、`CONFIG_IKCONFIG_PROC=y`：运行时可从 `/proc/config.gz` 读取内核配置（同时包内和 `/boot/config-7.4.0` 也有）。
  - `CONFIG_TMPFS_POSIX_ACL=y`（自动选中 `TMPFS_XATTR`）与 `CONFIG_EXT4_FS_POSIX_ACL=y`：devtmpfs（基于 shmem）支持 POSIX ACL，消除 systemd-udevd 对 `/dev/snd/*`、`/dev/rfkill`、`/dev/timer` 设置 ACL 时的 `Failed to apply ACL: Operation not supported`；ext4 rootfs 也可用 ACL。

硬件支持（全部实测正常，`systemctl --failed` 为空）：

- eMMC `mmcblk1` p1–p5、ext4 rootfs、USB DWC2 gadget、RNDIS/ECM/br0 `10.1.2.3` + SSH
- SPI ILI9341 LCD（fbtft/fb_ili9341 built-in，`/dev/fb0` + fbcon tty1）+ Xorg fbdev + PyboardGUI（`NRestarts=0`）
- 触摸 `ns2009`（`/dev/input/touchscreen`）、gpio-keys、LEDs、watchdog、ramoops/pstore
- 温度传感器 RK3308BS：移植 vendor 4.4/6.1 `rockchip_thermal` 的 `rk3308`/`rk3308bs` 支持（通过 GRF_CHIP_ID `0xff000800 == 0x3308c` 识别 BS，单 CPU 通道，线性转换 k=2699/b=2796，TSADC 时钟 4MHz）；实测 `/sys/class/thermal/thermal_zone0` 为 `soc-thermal`，温度读数约 `29600`（29.6°C）
- USB UVC 摄像头：`CONFIG_MEDIA_CAMERA_SUPPORT=y`、`CONFIG_VIDEO_DEV=y`、`CONFIG_USB_VIDEO_CLASS=y`（UVC 以内置驱动注册，实测接入 `038f:6001` USB Camera 生成 `/dev/video0`、`/dev/video1`）
- WiFi RTL8723DS（`rtw88_8723ds`，`wlan0` 可扫描；efuse 无 MAC，按板持久化 `/data/wifimac.txt` 后由 udev 设置）
- 蓝牙 RTL8723DS（`hci_uart`+`btrtl` serdev H5，`hci0` UP RUNNING，BD `00:E0:4C:23:99:87`）
- 音频 RK3308 codec + `rk3308-i2s-tdm` + simple-audio-card（`/proc/asound/cards` 有 `rockchip,rk3308-acodec`）
- 扩展板 3.3V：移植 `rk3308-gpio-init`，GPIO20 内核启动拉高（`/sys/devices/platform/vcc-3v3-out-init/enable` = 1），rc.local 的 GPIO20 hack 保持注释
- pinpong GD32 扩展驱动：由 `pinpong-module/` submodule 从 vendor 6.1 模块反编译重建并适配 7.4，构建时自动编成 `/lib/modules/7.4.0/updates/pinpong_linux_module.ko`；`pinpong/base/gd32/anaysis.py` 直接从内核模块路径加载（旧的 Python 目录内 `4_4/6_1` 模块已删除）

## 内容

- `configs/unihikerM10_mainline_defconfig`：由 vendor defconfig + mainline Kconfig 工具生成的 RK3308-only defconfig
- `assets/rk3308bs-unihikerM10.dtb`：原始 V1.6 vendor DTB（md5 `81b48225efe078e60bfa5bc43bdf7c71`，不改）
- `overlays/rk3308-m10-mainline.dts`：mainline glue（uart4 bluetooth serdev / acodec / simple-audio-card / vccio_sd fixed）
- `assets/rootfs/`：包内 rootfs 集成文件（`/usr/local/sbin/set-unihiker-wifi-mac.sh`、`/etc/udev/rules.d/70-unihiker-wifi-mac.rules`、`/etc/modules-load.d/unihiker-mainline.conf`）
- `assets/firmware/`：`rtw88/rtw8723d_fw.bin`、`rtl_bt/rtl8723ds_fw.bin`、`rtl_bt/rtl8723ds_config.bin`
- `packaging/postinst` / `packaging/postrm`：把包内 `/usr/lib/unihiker-kernel/7.4.0/boot/` 的启动文件（含 `config-7.4.0`）复制到 vfat `/boot`（避免 dpkg 在 vfat 上做 symlink 备份失败），并保留 `/boot/uEnv.txt` 原有 `extraargs=`；卸载时清理
- `patches/`：
  - `0001-gpiolib-use-0-based-GPIO-DYNAMIC_BASE.patch`
  - `0002-misc-add-rk3308-gpio-init-driver.patch`
  - `0003-input-add-ns2009-touchscreen-driver.patch`
  - `0004-ASoC-rk3308-codec-vendor-clock-and-reset-names.patch`
  - `0005-8250_dw-rk3308-clock-and-no-dma.patch`
  - `0006-pinctrl-rockchip-tolerate-unsupported-drive-strength.patch`
  - `0007-thermal-rockchip-add-rk3308-and-rk3308bs-tsadc-support.patch`
- `boot/boot.cmd.mainline`、`boot/uEnv.txt.mainline`（`@INITRDSIZE@` 由构建时替换）、`boot/initramfs-init.c`、`boot/initramfs-debug-init.c`
- `scripts/fetch-sources.sh`、`scripts/build-in-container.sh`、`scripts/verify.sh`
- `DEBUGGING.md`：调试记录、UNIHIKER 6.1 内核魔改清单
- `pinpong-module/`：反编译重建的 pinpong 驱动源码 submodule（`https://github.com/Wtada233/unihiker-m10-pinpong-module`）

## 构建

```sh
./build.sh
# 或 make build
```

容器内流程：拉取 pinned mainline 源码并应用 `patches/*.patch` → `make unihikerM10_mainline_defconfig` + `olddefconfig` → 编译 `Image` + modules（fbtft/fb_ili9341/backlight 为 built-in）→ 编译 `pinpong-module` submodule 并安装到 `/lib/modules/7.4.0/updates/` → 编译静态 initramfs（normal + debug）→ 生成 boot.cmd/boot.scr/uEnv.txt/overlay → 组装 `/usr/lib/unihiker-kernel/7.4.0/boot/`、`/lib/modules/7.4.0`、firmware、udev/模块配置 → 用 **gzip** 打包 deb（板子 512M 内存，xz/zstd 高压缩比解压会把 dpkg-deb OOM kill）→ `verify.sh` 校验包内容/哈希/模块/`modules.builtin`。

## 板子安装与升级

```sh
scp out/unihiker-kernel-7.4.0_7.4.0-1+unihiker0.6.0_arm64.deb root@10.1.2.3:/tmp/
ssh root@10.1.2.3
dpkg -i /tmp/unihiker-kernel-7.4.0_7.4.0-1+unihiker0.6.0_arm64.deb
apt-mark hold unihiker-kernel-7.4.0
```

包内容：

- `/usr/lib/unihiker-kernel/7.4.0/boot/`：vmlinuz-7.4.0、initrd.img-7.4.0、config-7.4.0、dtbs/7.4.0/rockchip/...、boot.cmd、boot.scr、uEnv.txt（postinst 拷贝到 `/boot`，保留已有 `extraargs=`）
- `/lib/modules/7.4.0/**` + `modules.dep` 等
- `/lib/modules/7.4.0/updates/pinpong_linux_module.ko`（pinpong GD32 扩展驱动，vermagic 7.4.0）
- `/lib/firmware/rtw88/rtw8723d_fw.bin`、`/lib/firmware/rtl_bt/rtl8723ds_{fw,config}.bin`
- `/usr/local/sbin/set-unihiker-wifi-mac.sh`、`/etc/udev/rules.d/70-unihiker-wifi-mac.rules`
- `/etc/modules-load.d/unihiker-mainline.conf`（`hci_uart`）
- 重新执行 `dpkg -i` 已验证可在 vfat `/boot` 上安全升级；`dpkg -i` 后 `apt-mark showhold` 会被清掉，**升级后需要重新 `apt-mark hold unihiker-kernel-7.4.0`**。

## 产物（`out/`）

- `unihiker-kernel-7.4.0_7.4.0-1+unihiker0.6.0_arm64.deb`：7.2M，sha256 `daa7b5e060200315a19eea0fc2687dbc39f4d1ef10628743eb2e08b62f5dcb3a`
- `Image-7.4.0`：15M（16048136 bytes），sha256 `801322da353b2d7c7fc8e0f465d34f320c415a25b72c28b5f5612df110df9e08`
- `config-7.4.0`：sha256 `5044c143f22347d8c492557b7c44c146fd9ebcd514d0a8458f7f595d4a0b079f`
- `initrd.img-7.4.0`：sha256 `488a5951893a53d3cfb29e01564282ea798e34f59ae1803056ef307cf0cca645`
- `boot.cmd` sha256 `2ac3f86af73669c5fbf0162f2eca0a79a5a964cc9ec3b0c12343bb285881a256`，`boot.scr` sha256 `ed98bbcd44117ec999799f6c0dad7b0e026c323cc9ef3bff07ebf7cf30ee6ff8`
- `uEnv.txt` sha256 `f21028cf6d024ff02a8ed2b74c9f36c1b948bd9fbe5155dfa67cecf4c50729b7`
- `modules-7.4.0.tar.gz`：1.3M，sha256 `8a00d552e35f9c94d6dd1c5ead6960f7652a02379550baea0a684be60902ddde`
- `pinpong_linux_module.ko`：sha256 `793a0ad6a0cb2f183fb4db0730b2052828fac67a22f39ed2b63e30a462d7b845`
- `rk3308-m10-mainline.dtbo`：sha256 `4cccd7c03922302f6b4ae9f21015049117f58cd98adba5a70c858251093842ad`
- `boot.scr`、`boot.cmd`、`uEnv.txt`、`rk3308bs-unihikerM10.dtb`、`initrd-debug.img`、`vmlinux-7.4.0`、`System.map-7.4.0`、`SHA256SUMS`

## 已知小提示

- `rtw88` probe 时 efuse 无有效 MAC，会先打印一条 `failed to get valid MAC address, using random`，随后 udev 规则按 `/data/wifimac.txt` 设置每板持久 MAC（当前板 `00:e0:4c:7e:5a:ac`，与 vendor 6.1 一致）
- `bluetoothd` 的 SAP 警告是 Debian 默认权限问题；`drm-logo@0` 空保留内存提示来自 vendor DTB，均无影响
- pinpong 模块已从 vendor 预编译 6.1 模块反编译重建并适配 7.4，随内核包安装到 `/lib/modules/7.4.0/updates/pinpong_linux_module.ko`；板子和备份 rootfs 的 `/usr/local/.../pinpong/base/gd32/` 下不再保留 `pinpong_linux_module_4_4.ko`、`pinpong_linux_module_6_1.ko` 等旧模块，`anaysis.py` 直接加载内核模块路径。
- 备份 rootfs（`backup/rsync-trixie-20261225-223100/rootfs` 与 `boot/` 快照）已同步到最新 `7.4.0` 内核包/配置，并完成 autoremove（85 个包）、purge `rockchip-overlay` + 9 个 `rc` 包、清理 6.1.118 残留模块/旧 fbtft/backlight 模块/`/root/xkb-ap` 源码副本、regulatory.db 切 upstream、删除孤儿 initramfs 钩子与 `/etc/kernel/cmdline`；dpkg 记录与 deb 一致（`dpkg --root=... --verify unihiker-kernel-7.4.0` 退出码 0）。
- **部署注意**：目标 rootfs 必须保持 Debian merged-usr 的 `/lib -> usr/lib` 符号链接；往 rootfs 解包含 `lib/` 目录项的 deb 时不要替换该链接，否则 `/lib/ld-linux-aarch64.so.1` 丢失会导致 initrd `exec /sbin/init` 返回 ENOENT、白屏并约 10 秒一轮重启。
- 精简配置未启用 `autofs4`，systemd 启动时会留一条 `Failed to find module 'autofs4'`，无功能影响
