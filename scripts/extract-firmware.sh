#!/bin/sh
# extract-firmware.sh - copy the proprietary WiFi firmware from YOUR OWN phone while it still
# runs the stock, rooted (Magisk) Android 12 A115FXXU4CWC1. These files are not redistributable,
# so they are not part of this repository.
#
#   adb devices            # phone with USB debugging on, root granted to "Shell"
#   sh scripts/extract-firmware.sh
#
# Result: pmaports/device/testing/firmware-samsung-a11/{wcnss.*,WCNSS_*}
# WCNSS_qcom_wlan_nv.bin / WCNSS_wlan_dictionary.dat come from /persist and are calibration
# data of this exact phone.
set -eu
F=pmaports/device/testing/firmware-samsung-a11
[ -d "$F" ] || { echo "run from the repository root"; exit 1; }
command -v adb >/dev/null || { echo "adb not found (apt install adb)"; exit 1; }
adb get-state >/dev/null || { echo "no phone on adb"; exit 1; }

FILES="
/vendor/firmware_mnt/image/wcnss.mdt
/vendor/firmware_mnt/image/wcnss.b00
/vendor/firmware_mnt/image/wcnss.b01
/vendor/firmware_mnt/image/wcnss.b02
/vendor/firmware_mnt/image/wcnss.b04
/vendor/firmware_mnt/image/wcnss.b06
/vendor/firmware_mnt/image/wcnss.b09
/vendor/firmware_mnt/image/wcnss.b10
/vendor/firmware_mnt/image/wcnss.b11
/vendor/firmware_mnt/image/wcnss.b12
/vendor/firmware/wlan/prima/WCNSS_cfg.dat
/vendor/etc/wifi/WCNSS_qcom_cfg.ini
/mnt/vendor/persist/WCNSS_qcom_wlan_nv.bin
/mnt/vendor/persist/WCNSS_wlan_dictionary.dat
"
for f in $FILES; do
	b=${f##*/}
	# copy through /data/local/tmp as root; never stream binaries through "adb exec-out" on Windows
	adb shell "su -c 'cp $f /data/local/tmp/$b && chmod 644 /data/local/tmp/$b'" \
		|| { echo "cannot read $f (root?)"; exit 1; }
	adb pull "/data/local/tmp/$b" "$F/$b" >/dev/null
	adb shell "rm -f /data/local/tmp/$b"
	printf '%-28s %s\n' "$b" "$(sha256sum "$F/$b" | cut -c1-16)"
done
echo
echo "Done. Update checksums: pmbootstrap checksum firmware-samsung-a11"
