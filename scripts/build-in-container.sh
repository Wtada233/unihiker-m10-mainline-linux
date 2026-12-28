#!/usr/bin/env bash
set -euo pipefail

ROOT="${ROOT:-/work}"
KSRC="$ROOT/.work/linux-7.4"
KOBJ="$ROOT/.work/kbuild"
OUT="$ROOT/out"
ARCH=arm64
CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
JOBS="${JOBS:-$(nproc)}"

export LC_ALL=C
export TZ=UTC
export LOCALVERSION=""
export ARCH CROSS_COMPILE
export KBUILD_BUILD_USER="${KBUILD_BUILD_USER:-unihiker}"
export KBUILD_BUILD_HOST="${KBUILD_BUILD_HOST:-unihiker-kbuild}"
export KBUILD_BUILD_VERSION="${KBUILD_BUILD_VERSION:-1}"
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-1793348638}"
export KBUILD_BUILD_TIMESTAMP="${KBUILD_BUILD_TIMESTAMP:-$(date -u -d "@$SOURCE_DATE_EPOCH" '+%a %b %d %H:%M:%S UTC %Y')}"

[ -d "$KSRC/.git" ] || { echo "missing $KSRC; run scripts/fetch-sources.sh" >&2; exit 1; }

rm -rf "$KOBJ" "$OUT"
mkdir -p "$KOBJ" "$OUT"

echo "==> Configuring mainline 7.4 (UNIHIKER-derived RK3308-only defconfig)"
install -m 644 "$ROOT/configs/unihikerM10_mainline_defconfig" \
    "$KSRC/arch/arm64/configs/unihikerM10_mainline_defconfig"
make -C "$KSRC" O="$KOBJ" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" unihikerM10_mainline_defconfig
make -C "$KSRC" O="$KOBJ" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

grep -q '^CONFIG_ARCH_ROCKCHIP=y$' "$KOBJ/.config"
grep -q '^CONFIG_MMC_DW_ROCKCHIP=y$' "$KOBJ/.config"
grep -q '^CONFIG_EXT4_FS=y$' "$KOBJ/.config"
grep -q '^CONFIG_SERIAL_8250_CONSOLE=y$' "$KOBJ/.config"
grep -q '^CONFIG_USB_DWC2=y$' "$KOBJ/.config"
grep -q '^CONFIG_USB_CONFIGFS=y$' "$KOBJ/.config"
grep -q '^CONFIG_USB_CONFIGFS_RNDIS=y$' "$KOBJ/.config"
grep -q '^CONFIG_USB_CONFIGFS_ECM=y$' "$KOBJ/.config"
grep -q '^CONFIG_PSTORE_RAM=y$' "$KOBJ/.config"
grep -q '^CONFIG_SPI_ROCKCHIP=y$' "$KOBJ/.config"
grep -q '^CONFIG_IKCONFIG=y$' "$KOBJ/.config"
grep -q '^CONFIG_IKCONFIG_PROC=y$' "$KOBJ/.config"
grep -q '^CONFIG_TMPFS_POSIX_ACL=y$' "$KOBJ/.config"
grep -q '^CONFIG_TMPFS_XATTR=y$' "$KOBJ/.config"
grep -q '^CONFIG_MEDIA_CAMERA_SUPPORT=y$' "$KOBJ/.config"
grep -q '^CONFIG_USB_VIDEO_CLASS=y$' "$KOBJ/.config"
grep -q '^CONFIG_BACKLIGHT_CLASS_DEVICE=y$' "$KOBJ/.config"
grep -q '^CONFIG_FB_TFT=y$' "$KOBJ/.config"
grep -q '^CONFIG_FB_TFT_ILI9341=y$' "$KOBJ/.config"
grep -q '^CONFIG_BRIDGE=m$' "$KOBJ/.config"
grep -q '^CONFIG_GPIO_SYSFS=y$' "$KOBJ/.config"
grep -q '^CONFIG_RTW88_8723DS=m$' "$KOBJ/.config"
grep -q '^CONFIG_BT_HCIUART_RTL=y$' "$KOBJ/.config"
grep -q '^CONFIG_TOUCHSCREEN_NS2009=m$' "$KOBJ/.config"
grep -q '^CONFIG_BT_RFCOMM=m$' "$KOBJ/.config"
grep -q '^CONFIG_BT_BNEP=m$' "$KOBJ/.config"
grep -q '^CONFIG_BT_HIDP=m$' "$KOBJ/.config"

echo "==> Building mainline Image and modules (board DTB is assets/rk3308bs-unihikerM10.dtb)"
make -C "$KSRC" O="$KOBJ" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" LOCALVERSION= -j"$JOBS" Image modules
KREL="$(cat "$KOBJ/include/config/kernel.release")"
echo "==> Kernel release: $KREL"

echo "==> Building pinpong module (pinpong-module submodule)"
PINPONG_DIR="$ROOT/pinpong-module"
[ -f "$PINPONG_DIR/Makefile" ] || {
    echo "missing $PINPONG_DIR/Makefile; run: git submodule update --init --recursive" >&2
    exit 1
}
make -C "$KOBJ" M="$PINPONG_DIR" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" modules

PKG="unihiker-kernel-$KREL"
VERSION="${VERSION:-$KREL-1+unihiker0.6.0}"
DEB="$OUT/${PKG}_${VERSION}_arm64.deb"
PKGROOT="$ROOT/.work/pkgroot"

echo "==> Building initramfs images"
INITRD_SRC="$ROOT/.work/initrd"
rm -rf "$INITRD_SRC" "$ROOT/.work/initrd-debug"
mkdir -p "$INITRD_SRC" "$ROOT/.work/initrd-debug"
aarch64-linux-gnu-gcc -static -Os -s -Wl,--build-id=none -o "$INITRD_SRC/init" \
    "$ROOT/boot/initramfs-init.c"
aarch64-linux-gnu-gcc -static -Os -s -Wl,--build-id=none -o "$ROOT/.work/initrd-debug/init" \
    "$ROOT/boot/initramfs-debug-init.c"
chmod 755 "$INITRD_SRC/init" "$ROOT/.work/initrd-debug/init"
touch -d "@$SOURCE_DATE_EPOCH" "$INITRD_SRC/init" "$ROOT/.work/initrd-debug/init"
(cd "$INITRD_SRC" && find . -print0 | sort -z | \
    cpio --null --reproducible --owner=0:0 -o -H newc 2>/dev/null | gzip -9n) \
    > "$OUT/initrd.img-$KREL"
(cd "$ROOT/.work/initrd-debug" && find . -print0 | sort -z | \
    cpio --null --reproducible --owner=0:0 -o -H newc 2>/dev/null | gzip -9n) \
    > "$OUT/initrd-debug.img"
INITRD_SIZE="$(stat -c%s "$OUT/initrd.img-$KREL")"
INITRD_SIZE_HEX="$(printf '0x%x' "$INITRD_SIZE")"
echo "==> initrd.img-$KREL: $INITRD_SIZE bytes ($INITRD_SIZE_HEX)"

echo "==> Building boot script, uEnv and overlay"
install -m 644 "$ROOT/boot/boot.cmd.mainline" "$OUT/boot.cmd"
if command -v mkimage >/dev/null 2>&1; then
    mkimage -C none -A arm -T script -d "$OUT/boot.cmd" "$OUT/boot.scr" >/dev/null
else
    echo "mkimage not found (u-boot-tools missing)" >&2
    exit 1
fi
sed "s/@INITRDSIZE@/$INITRD_SIZE_HEX/" "$ROOT/boot/uEnv.txt.mainline" > "$OUT/uEnv.txt"
DTC="$KOBJ/scripts/dtc/dtc"
[ -x "$DTC" ] || DTC=dtc
"$DTC" -@ -I dts -O dtb -o "$OUT/rk3308-m10-mainline.dtbo" \
    "$ROOT/overlays/rk3308-m10-mainline.dts"

echo "==> Staging kernel Debian package"
rm -rf "$PKGROOT"
mkdir -p "$PKGROOT"
make -C "$KSRC" O="$KOBJ" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" LOCALVERSION= \
    INSTALL_MOD_PATH="$PKGROOT" INSTALL_MOD_STRIP=1 DEPMOD=true modules_install \
    >/tmp/mainline-modules-install.log 2>&1
make -C "$KOBJ" M="$PINPONG_DIR" ARCH="$ARCH" CROSS_COMPILE="$CROSS_COMPILE" \
    INSTALL_MOD_PATH="$PKGROOT" INSTALL_MOD_STRIP=1 DEPMOD=true modules_install \
    >/tmp/pinpong-modules-install.log 2>&1
rm -f "$PKGROOT/lib/modules/$KREL/build" "$PKGROOT/lib/modules/$KREL/source"
depmod -a -b "$PKGROOT" "$KREL"

BOOTSTAGE="$PKGROOT/usr/lib/unihiker-kernel/$KREL/boot"
install -D -m 644 "$KOBJ/arch/arm64/boot/Image" "$BOOTSTAGE/vmlinuz-$KREL"
install -D -m 644 "$OUT/initrd.img-$KREL" "$BOOTSTAGE/initrd.img-$KREL"
install -D -m 644 "$ROOT/assets/rk3308bs-unihikerM10.dtb" \
    "$BOOTSTAGE/dtbs/$KREL/rockchip/rk3308bs-unihikerM10.dtb"
install -D -m 644 "$OUT/rk3308-m10-mainline.dtbo" \
    "$BOOTSTAGE/dtbs/$KREL/rockchip/overlay/rk3308-m10-mainline.dtbo"
install -D -m 644 "$OUT/boot.cmd" "$BOOTSTAGE/boot.cmd"
install -D -m 644 "$OUT/boot.scr" "$BOOTSTAGE/boot.scr"
install -D -m 644 "$OUT/uEnv.txt" "$BOOTSTAGE/uEnv.txt"
install -D -m 644 "$KOBJ/.config" "$BOOTSTAGE/config-$KREL"

install -D -m 644 "$ROOT/assets/firmware/rtw88/rtw8723d_fw.bin" \
    "$PKGROOT/lib/firmware/rtw88/rtw8723d_fw.bin"
install -D -m 644 "$ROOT/assets/firmware/rtl_bt/rtl8723ds_fw.bin" \
    "$PKGROOT/lib/firmware/rtl_bt/rtl8723ds_fw.bin"
install -D -m 644 "$ROOT/assets/firmware/rtl_bt/rtl8723ds_config.bin" \
    "$PKGROOT/lib/firmware/rtl_bt/rtl8723ds_config.bin"
install -D -m 755 "$ROOT/assets/rootfs/usr/local/sbin/set-unihiker-wifi-mac.sh" \
    "$PKGROOT/usr/local/sbin/set-unihiker-wifi-mac.sh"
install -D -m 644 "$ROOT/assets/rootfs/etc/udev/rules.d/70-unihiker-wifi-mac.rules" \
    "$PKGROOT/etc/udev/rules.d/70-unihiker-wifi-mac.rules"
install -D -m 644 "$ROOT/assets/rootfs/etc/modules-load.d/unihiker-mainline.conf" \
    "$PKGROOT/etc/modules-load.d/unihiker-mainline.conf"

find "$PKGROOT" -exec touch -h -d "@$SOURCE_DATE_EPOCH" {} +
mkdir -p "$PKGROOT/DEBIAN"
sed "s/@KREL@/$KREL/g" "$ROOT/packaging/postinst" > "$PKGROOT/DEBIAN/postinst"
sed "s/@KREL@/$KREL/g" "$ROOT/packaging/postrm" > "$PKGROOT/DEBIAN/postrm"
chmod 755 "$PKGROOT/DEBIAN/postinst" "$PKGROOT/DEBIAN/postrm"
INSTALLED_SIZE="$(du -sk --exclude=DEBIAN "$PKGROOT" | awk '{print $1}')"
cat > "$PKGROOT/DEBIAN/control" <<EOF2
Package: $PKG
Version: $VERSION
Section: kernel
Priority: optional
Architecture: arm64
Maintainer: LankeOS <root@unihiker>
Installed-Size: $INSTALLED_SIZE
Description: UNIHIKER M10 Linux kernel $KREL (mainline)
EOF2
printf '%s\n' \
    /etc/udev/rules.d/70-unihiker-wifi-mac.rules \
    /etc/modules-load.d/unihiker-mainline.conf > "$PKGROOT/DEBIAN/conffiles"
(
    cd "$PKGROOT"
    find . -path ./DEBIAN -prune -o -type f -print \
        | sed 's#^\./##' | sort | xargs md5sum > DEBIAN/md5sums
)
rm -f "$DEB"
# Use gzip compression: the board has only 512 MiB RAM and dpkg-deb # decompressing a high-ratio xz/zstd package can be OOM-killed there.
dpkg-deb -Zgzip --build --root-owner-group "$PKGROOT" "$DEB" >/dev/null

install -m 644 "$KOBJ/arch/arm64/boot/Image" "$OUT/Image-$KREL"
install -m 644 "$KOBJ/vmlinux" "$OUT/vmlinux-$KREL"
install -m 644 "$KOBJ/System.map" "$OUT/System.map-$KREL"
install -m 644 "$KOBJ/.config" "$OUT/config-$KREL"
install -m 644 "$PINPONG_DIR/pinpong_linux_module.ko" "$OUT/pinpong_linux_module.ko"
install -m 644 "$ROOT/assets/rk3308bs-unihikerM10.dtb" \
    "$OUT/rk3308bs-unihikerM10.dtb"
tar -C "$PKGROOT/lib/modules/$KREL" -czf "$OUT/modules-$KREL.tar.gz" .

"$ROOT/scripts/verify.sh" "$OUT" "$KREL" "$DEB"
(
    cd "$OUT"
    rm -f SHA256SUMS
    find . -maxdepth 1 -type f ! -name SHA256SUMS -printf '%f\n' | sort \
        | xargs sha256sum > SHA256SUMS
)
echo "==> Done: $DEB"
