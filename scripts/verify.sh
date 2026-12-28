#!/usr/bin/env bash
set -euo pipefail

OUT="$1"
KREL="$2"
DEB="$3"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
PROOT="$TMP/root"

[ -s "$OUT/Image-$KREL" ]
[ -s "$OUT/vmlinux-$KREL" ]
[ -s "$OUT/System.map-$KREL" ]
[ -s "$OUT/config-$KREL" ]
[ -s "$OUT/modules-$KREL.tar.gz" ]
[ -s "$OUT/pinpong_linux_module.ko" ]
[ -s "$OUT/boot.cmd" ]
[ -s "$OUT/boot.scr" ]
[ -s "$OUT/uEnv.txt" ]
[ -s "$OUT/initrd.img-$KREL" ]
[ -s "$OUT/initrd-debug.img" ]
[ -s "$OUT/rk3308-m10-mainline.dtbo" ]
[ -s "$DEB" ]

strings "$OUT/Image-$KREL" | grep 'Linux version 7\.4' >/dev/null
grep -q '^CONFIG_ARCH_ROCKCHIP=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_MMC_DW_ROCKCHIP=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_EXT4_FS=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_SERIAL_8250_DW=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_SERIAL_8250_CONSOLE=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_DWC2=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_CONFIGFS=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_CONFIGFS_RNDIS=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_CONFIGFS_ECM=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_CONFIGFS_ACM=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_PSTORE_RAM=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_DW_WATCHDOG=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_SPI_ROCKCHIP=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_IKCONFIG=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_IKCONFIG_PROC=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_TMPFS_POSIX_ACL=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_TMPFS_XATTR=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_MEDIA_CAMERA_SUPPORT=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_USB_VIDEO_CLASS=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_BACKLIGHT_CLASS_DEVICE=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_FB_TFT=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_FB_TFT_ILI9341=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_BRIDGE=m$' "$OUT/config-$KREL"
grep -q '^CONFIG_GPIO_SYSFS=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_RTW88_8723DS=m$' "$OUT/config-$KREL"
grep -q '^CONFIG_BT_HCIUART_RTL=y$' "$OUT/config-$KREL"
grep -q '^CONFIG_TOUCHSCREEN_NS2009=m$' "$OUT/config-$KREL"
grep -q '^CONFIG_BT_RFCOMM=m$' "$OUT/config-$KREL"
grep -q '^CONFIG_BT_BNEP=m$' "$OUT/config-$KREL"
grep -q '^CONFIG_BT_HIDP=m$' "$OUT/config-$KREL"
grep -q 'rk3308_gpio_init_probe' "$OUT/System.map-$KREL"

printf '%s  %s\n' '81b48225efe078e60bfa5bc43bdf7c71' \
    "$OUT/rk3308bs-unihikerM10.dtb" | md5sum -c - >/dev/null
[ ! -e "$OUT/rk3308-unihiker-m10-v1.2-mainline.dtb" ]

INITRD_SIZE="$(stat -c%s "$OUT/initrd.img-$KREL")"
INITRD_SIZE_HEX="$(printf '0x%x' "$INITRD_SIZE")"
grep -q "^initrdsize=$INITRD_SIZE_HEX$" "$OUT/uEnv.txt"
grep -q '^overlays=rk3308-m10-mainline$' "$OUT/uEnv.txt"
grep -q '^kernelversion=7.4.0$' "$OUT/uEnv.txt"
! grep -q '@INITRDSIZE@' "$OUT/uEnv.txt"
grep -q 'panic=0' "$OUT/boot.cmd"
grep -q 'setenv fdt_addr_r "0x05000000"' "$OUT/boot.cmd"
grep -q 'setenv load_addr "0x06000000"' "$OUT/boot.cmd"

TAR_LIST="$(tar tzf "$OUT/modules-$KREL.tar.gz")"
for mod in bridge.ko ns2009.ko rtw88_8723ds.ko rtw88_8723d.ko rtw88_sdio.ko rtw88_core.ko hci_uart.ko btrtl.ko pinpong_linux_module.ko; do
    printf '%s\n' "$TAR_LIST" | grep "/$mod$" >/dev/null
done

# ---- Debian package verification ----
[ "$(dpkg-deb -f "$DEB" Package)" = "unihiker-kernel-$KREL" ]
[ "$(dpkg-deb -f "$DEB" Architecture)" = "arm64" ]
dpkg-deb -f "$DEB" Version | grep -q "^$KREL-"
dpkg-deb -x "$DEB" "$PROOT"
dpkg-deb -e "$DEB" "$PROOT/DEBIAN"

[ -x "$PROOT/DEBIAN/postinst" ]
[ -x "$PROOT/DEBIAN/postrm" ]
BSTAGE="$PROOT/usr/lib/unihiker-kernel/$KREL/boot"
[ -f "$BSTAGE/vmlinuz-$KREL" ]
[ -f "$BSTAGE/initrd.img-$KREL" ]
[ -f "$BSTAGE/config-$KREL" ]
[ -f "$BSTAGE/boot.cmd" ]
[ -f "$BSTAGE/boot.scr" ]
[ -f "$BSTAGE/uEnv.txt" ]
[ -f "$BSTAGE/dtbs/$KREL/rockchip/rk3308bs-unihikerM10.dtb" ]
[ -f "$BSTAGE/dtbs/$KREL/rockchip/overlay/rk3308-m10-mainline.dtbo" ]
[ -f "$PROOT/lib/modules/$KREL/modules.dep" ]
[ -x "$PROOT/usr/local/sbin/set-unihiker-wifi-mac.sh" ]
[ -f "$PROOT/etc/udev/rules.d/70-unihiker-wifi-mac.rules" ]
[ -f "$PROOT/etc/modules-load.d/unihiker-mainline.conf" ]
grep -qx 'hci_uart' "$PROOT/etc/modules-load.d/unihiker-mainline.conf"

cmp -s "$OUT/Image-$KREL" "$BSTAGE/vmlinuz-$KREL"
cmp -s "$OUT/initrd.img-$KREL" "$BSTAGE/initrd.img-$KREL"
cmp -s "$OUT/config-$KREL" "$BSTAGE/config-$KREL"
cmp -s "$OUT/boot.cmd" "$BSTAGE/boot.cmd"
cmp -s "$OUT/boot.scr" "$BSTAGE/boot.scr"
cmp -s "$OUT/uEnv.txt" "$BSTAGE/uEnv.txt"
cmp -s "$OUT/rk3308-m10-mainline.dtbo" \
    "$BSTAGE/dtbs/$KREL/rockchip/overlay/rk3308-m10-mainline.dtbo"
cmp -s "$OUT/rk3308bs-unihikerM10.dtb" \
    "$BSTAGE/dtbs/$KREL/rockchip/rk3308bs-unihikerM10.dtb"

for mod in bridge.ko ns2009.ko rtw88_8723ds.ko hci_uart.ko btrtl.ko pinpong_linux_module.ko; do
    find "$PROOT/lib/modules/$KREL" -name "$mod" | grep -q .
done
grep -q 'drivers/staging/fbtft/fb_ili9341' "$PROOT/lib/modules/$KREL/modules.builtin"
grep -q 'drivers/staging/fbtft/fbtft' "$PROOT/lib/modules/$KREL/modules.builtin"
grep -q 'kernel/drivers/input/touchscreen/ns2009.ko' "$PROOT/lib/modules/$KREL/modules.dep"
grep -q 'kernel/drivers/net/wireless/realtek/rtw88/rtw88_8723ds.ko' "$PROOT/lib/modules/$KREL/modules.dep"
grep -q 'kernel/drivers/bluetooth/hci_uart.ko' "$PROOT/lib/modules/$KREL/modules.dep"
[ -f "$PROOT/lib/modules/$KREL/updates/pinpong_linux_module.ko" ]
grep -q 'updates/pinpong_linux_module.ko:' "$PROOT/lib/modules/$KREL/modules.dep"
modinfo "$OUT/pinpong_linux_module.ko" | grep -q 'name: *pinpong_linux_module'
modinfo "$OUT/pinpong_linux_module.ko" | grep -q 'vermagic: *7\.4\.0'
modinfo "$PROOT/lib/modules/$KREL/updates/pinpong_linux_module.ko" | grep -q 'vermagic: *7\.4\.0'

printf '%s  %s\n' 'ea7a621393871e579bcca1b9539e9639' \
    "$PROOT/lib/firmware/rtw88/rtw8723d_fw.bin" | md5sum -c - >/dev/null
printf '%s  %s\n' 'f637f9946ea3ade8acc1ced9c692a2e3' \
    "$PROOT/lib/firmware/rtl_bt/rtl8723ds_fw.bin" | md5sum -c - >/dev/null
printf '%s  %s\n' 'b39f6aaf6e2a3796c2cd1f651a425c79' \
    "$PROOT/lib/firmware/rtl_bt/rtl8723ds_config.bin" | md5sum -c - >/dev/null

if grep -R -a -q '/usr/lib/rk3308bs/modules' "$PROOT/lib/modules/$KREL" 2>/dev/null; then
    echo "unexpected BSP module reference" >&2
    exit 1
fi

echo "VERIFY OK: mainline $KREL ($(basename "$DEB"))"
