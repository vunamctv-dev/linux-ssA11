#!/bin/sh
# flash.sh - write the Linux boot image and root filesystem with heimdall (Download mode).
# THIS ERASES ANDROID (the USERDATA partition is replaced by the Linux root filesystem).
# Make full partition backups first (see docs/INSTALL.md).
#
# Download mode: power off -> hold Vol+ and Vol- -> plug the USB cable -> press Vol+.
# Windows: heimdall.exe + Zadig (WinUSB driver on device "SDM429", 04E8:685D), same arguments.
#
# Usage: sh scripts/flash.sh out/boot.img out/samsung-a11.img
set -eu
BOOT=${1:?boot.img}
ROOT=${2:?samsung-a11.img}
[ -f "$BOOT" ] && [ -f "$ROOT" ] || { echo "file not found"; exit 1; }
command -v heimdall >/dev/null || { echo "heimdall not found (apt install heimdall-flash)"; exit 1; }
heimdall detect || { echo "phone not in Download mode"; exit 1; }
printf "This replaces Android on the connected phone. Type YES to continue: "
read -r a; [ "$a" = YES ] || exit 1

heimdall flash --USERDATA "$ROOT" --BOOT "$BOOT"
echo "Done. The phone reboots into Linux (first boot resizes the root filesystem)."
echo "USB cable: ssh user@172.16.42.1   (PC gets 172.16.42.2 by DHCP)"
