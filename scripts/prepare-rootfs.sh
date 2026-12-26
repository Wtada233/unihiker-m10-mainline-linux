#!/usr/bin/env bash
# Apply UNIHIKER M10 mainline rootfs cleanups to a Debian 13 rootfs tree.
# Usage: sudo scripts/prepare-rootfs.sh /path/to/rootfs
# Requires a chroot that can execute arm64 binaries (qemu-user-static/binfmt
# or native arm64 host). Idempotent; does not rebuild the kernel package.
set -euo pipefail

ROOT="${1:?usage: $0 <rootfs-dir>}"
[ -d "$ROOT/etc" ] && [ -x "$ROOT/usr/bin/dpkg" ] || {
    echo "not a Debian rootfs: $ROOT" >&2
    exit 1
}

run() {
    if command -v arch-chroot >/dev/null 2>&1; then
        arch-chroot -r "$ROOT" "$@"
    else
        chroot "$ROOT" "$@"
    fi
}

# 1. Remove vendor rockchip-overlay package (mainline boots via /boot/* directly).
if run dpkg-query -W -f='${Status}\n' rockchip-overlay 2>/dev/null | grep -q '^install ok installed$'; then
    run env DEBIAN_FRONTEND=noninteractive dpkg --purge rockchip-overlay
fi

# 2. Purge old residual-config packages that only exist in `rc` state.
for pkg in \
    imagemagick-6-common \
    jupyter-nbextension-jupyter-js-widgets \
    libglib2.0-0 \
    libgtk-3-0 \
    libgtk2.0-0 \
    libmagic1 \
    libqt5core5a \
    libqt5gui5 \
    policykit-1; do
    if run dpkg-query -W -f='${Status}\n' "$pkg" 2>/dev/null | grep -q '^deinstall ok config-files$'; then
        run env DEBIAN_FRONTEND=noninteractive dpkg --purge "$pkg"
    fi
done

# 3. Orphan initramfs hook / kernel cmdline not owned by any package.
rm -f "$ROOT/etc/initramfs/post-update.d/update-uenv"
rmdir --ignore-fail-on-non-empty "$ROOT/etc/initramfs/post-update.d" "$ROOT/etc/initramfs" 2>/dev/null || true
rm -f "$ROOT/etc/kernel/cmdline"

# 4. Use upstream regulatory.db so mainline cfg80211 signature check passes.
if [ -e "$ROOT/lib/firmware/regulatory.db-upstream" ]; then
    run update-alternatives --set regulatory.db /lib/firmware/regulatory.db-upstream
fi

echo "rootfs cleanup applied: $ROOT"
