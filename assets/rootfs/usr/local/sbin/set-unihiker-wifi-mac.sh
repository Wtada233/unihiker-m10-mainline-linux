#!/bin/sh
# Mainline rtw88 has no valid MAC in efuse; use per-board persistent MAC.
# Vendor 6.1 stores its first-boot random MAC in /data/wifimac.txt; reuse it,
# or generate and persist one per board on first mainline boot.  Only run on
# mainline (mainline DTB overlay has the uart4 Bluetooth serdev node).
[ -e /proc/device-tree/serial@ff0e0000/bluetooth ] || exit 0

IFACE="${1:-wlan0}"
MACFILE=/data/wifimac.txt
MAC="$(cat "$MACFILE" 2>/dev/null | tr -d ' \t\r\n')"
if ! echo "$MAC" | /usr/bin/grep -qiE '^([0-9a-f]{2}:){5}[0-9a-f]{2}$'; then
    set -- $(/usr/bin/od -An -N5 -tx1 /dev/urandom)
    MAC="02:$1:$2:$3:$4:$5"
    mkdir -p /data
    echo "$MAC" > "$MACFILE"
    chmod 644 "$MACFILE"
fi
[ -e "/sys/class/net/$IFACE" ] || exit 0
/usr/sbin/ip link set dev "$IFACE" address "$MAC" 2>/dev/null || true
