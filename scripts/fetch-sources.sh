#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KSRC="$ROOT/.work/linux-7.4"

LINUX_REPO="https://github.com/torvalds/linux.git"
LINUX_COMMIT="87b69755cfd30f028f8f8822a7f1ea88036f7d88"

mkdir -p "$ROOT/.work"
if [ ! -d "$KSRC/.git" ]; then
    rm -rf "$KSRC"
    mkdir -p "$KSRC"
    git -C "$KSRC" init -q
    git -C "$KSRC" remote add origin "$LINUX_REPO"
fi

if ! git -C "$KSRC" cat-file -e "$LINUX_COMMIT^{commit}" 2>/dev/null; then
    git -C "$KSRC" fetch --depth 1 origin "$LINUX_COMMIT"
fi

git -C "$KSRC" checkout -q --detach "$LINUX_COMMIT"
git -C "$KSRC" reset -q --hard "$LINUX_COMMIT"
git -C "$KSRC" clean -fdxq

ACTUAL="$(git -C "$KSRC" rev-parse HEAD)"
[ "$ACTUAL" = "$LINUX_COMMIT" ] || {
    echo "mainline commit mismatch: expected $LINUX_COMMIT, got $ACTUAL" >&2
    exit 1
}

# Patch: use 0-based GPIO global numbers (vendor kernel behavior) so legacy
# sysfs GPIO numbers expected by vendor userspace (pyboardgui/pinpong) match.
for patch in "$ROOT"/patches/*.patch; do
    [ -e "$patch" ] || continue
    git -C "$KSRC" apply --check "$patch"
    git -C "$KSRC" apply "$patch"
done

[ -f "$KSRC/arch/arm64/boot/dts/rockchip/rk3308-unihiker-m10-v1.2.dts" ]
printf '%s  %s\n' '81b48225efe078e60bfa5bc43bdf7c71' \
    "$ROOT/assets/rk3308bs-unihikerM10.dtb" | md5sum -c -

echo "Mainline source ready: $LINUX_COMMIT"
