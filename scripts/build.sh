#!/bin/sh
# build.sh - build the Nura/postmarketOS image for the Galaxy A11 with pmbootstrap
# (Linux build host, run from the repository root).
#
# Prerequisites: pmbootstrap >= 3.x (pipx install pmbootstrap), done once:
#     pmbootstrap init      -> channel edge, any device for now (e.g. qemu-aarch64),
#                              UI "console", openrc; this script switches to samsung-a11
#   sh scripts/fetch-sources.sh /path/to/Kernel.tar.gz
#   sh scripts/extract-firmware.sh
#
# Usage: sh scripts/build.sh <password-for-user>
set -eu
PASSWORD=${1:?usage: sh scripts/build.sh <password for the default "user" account>}
[ -d pmaports/device/testing ] || { echo "run from the repository root"; exit 1; }
command -v pmbootstrap >/dev/null || { echo "pmbootstrap not found"; exit 1; }

PMAPORTS=$(pmbootstrap config aports 2>/dev/null | tr -d "[]' ," || true)
[ -d "$PMAPORTS/device/testing" ] || PMAPORTS="$(pmbootstrap config work)/cache_git/pmaports"
[ -d "$PMAPORTS/device/testing" ] || { echo "pmaports not found at $PMAPORTS (run pmbootstrap init first)"; exit 1; }

K=pmaports/device/testing/linux-samsung-a11
F=pmaports/device/testing/firmware-samsung-a11
for f in "$K/linux-samsung-a11-A115FXXU4CWC1.tar.gz" "$K/prima-3.0.11.85.9.tar.gz"; do
	[ -f "$f" ] || { echo "missing $f - run scripts/fetch-sources.sh"; exit 1; }
done
[ -f "$F/wcnss.mdt" ] || { echo "missing WiFi firmware - run scripts/extract-firmware.sh"; exit 1; }

echo "== 1. copy recipes into $PMAPORTS/device/testing"
for p in device-samsung-a11 linux-samsung-a11 firmware-samsung-a11 samsung-a11-tweaks; do
	rm -rf "$PMAPORTS/device/testing/$p"
	cp -a "pmaports/device/testing/$p" "$PMAPORTS/device/testing/$p"
done

echo "== 2. checksums (your tarballs/firmware differ from the author's)"
pmbootstrap checksum linux-samsung-a11 firmware-samsung-a11 device-samsung-a11 samsung-a11-tweaks

echo "== 3. configure"
pmbootstrap config device samsung-a11
pmbootstrap config ui console
pmbootstrap config extra_packages \
	networkmanager,networkmanager-wifi,networkmanager-cli,wpa_supplicant,iw,wireless-regdb,kmod,htop,nano,firmware-samsung-a11,samsung-a11-tweaks
pmbootstrap config hostname a11
# put your SSH public key(s) into the image:  pmbootstrap config ssh_keys True
#                                              pmbootstrap config ssh_key_glob "~/.ssh/*.pub"

echo "== 4. build packages (kernel takes a while)"
pmbootstrap -y build --arch aarch64 linux-samsung-a11 firmware-samsung-a11 device-samsung-a11 samsung-a11-tweaks

echo "== 5. root filesystem image"
pmbootstrap -y install --no-fde --password "$PASSWORD"

echo "== 6. export"
rm -rf out; mkdir -p out
pmbootstrap export out
ls -l out/
echo
echo "Flash with: sh scripts/flash.sh out/boot.img out/samsung-a11.img"
