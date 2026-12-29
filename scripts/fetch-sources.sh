#!/bin/sh
# fetch-sources.sh - prepare the two big source tarballs the kernel recipe needs
# (run on the Linux build host, from the repository root).
#
#   1) Samsung kernel source (GPL) - must be downloaded by hand (login required):
#        https://opensource.samsung.com  -> search "SM-A115F" -> release for A115FXXU4CWC1
#      Extract the zip, then pass its Kernel.tar.gz:
#        sh scripts/fetch-sources.sh /path/to/Kernel.tar.gz
#   2) Qualcomm prima WLAN driver 3.0.11.85.9 - cloned automatically from CodeLinaro.
#
# Both end up in pmaports/device/testing/linux-samsung-a11/.
set -eu
K=pmaports/device/testing/linux-samsung-a11
[ -d "$K" ] || { echo "run from the repository root"; exit 1; }
SAMSUNG_TGZ=${1:-}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
REPRO="--sort=name --mtime=2026-01-01 --owner=0 --group=0 --numeric-owner"

# ---------------------------------------------------------------- prima
PRIMA_TAG=LA.UM.9.6.2.c28-03900-89xx.0
PRIMA_COMMIT=5c9e9e7c845d7c31943822ad1d6e916273c30e17
if [ ! -f "$K/prima-3.0.11.85.9.tar.gz" ]; then
	echo "== cloning prima ($PRIMA_TAG)"
	# directory name must contain "opensource": its Kbuild then defines WLAN_OPEN_SOURCE,
	# exactly like the Android build of the stock module
	git clone --depth 1 --branch "$PRIMA_TAG" \
		https://git.codelinaro.org/clo/la/platform/vendor/qcom-opensource/wlan/prima.git \
		"$TMP/qcom-opensource-prima"
	got=$(git -C "$TMP/qcom-opensource-prima" rev-parse HEAD)
	[ "$got" = "$PRIMA_COMMIT" ] || echo "WARNING: prima commit $got (expected $PRIMA_COMMIT)"
	grep -q '"3.0.11.85.9"' "$TMP/qcom-opensource-prima/CORE/MAC/inc/qwlan_version.h" \
		|| { echo "prima is not version 3.0.11.85.9"; exit 1; }
	# shellcheck disable=SC2086
	tar -C "$TMP" --exclude=.git $REPRO -czf "$K/prima-3.0.11.85.9.tar.gz" qcom-opensource-prima
	echo "-> $K/prima-3.0.11.85.9.tar.gz"
fi

# ---------------------------------------------------------------- Samsung kernel
OUT="$K/linux-samsung-a11-A115FXXU4CWC1.tar.gz"
if [ ! -f "$OUT" ]; then
	[ -n "$SAMSUNG_TGZ" ] || { echo "Samsung Kernel.tar.gz not given (see the header of this script)"; exit 1; }
	echo "== repacking Samsung kernel source"
	mkdir -p "$TMP/kernel-a11q"
	tar -xzf "$SAMSUNG_TGZ" -C "$TMP/kernel-a11q"
	# some releases wrap the tree in one extra directory
	n=$(ls -A "$TMP/kernel-a11q" | wc -l)
	if [ "$n" = 1 ] && [ -d "$TMP/kernel-a11q/$(ls -A "$TMP/kernel-a11q")/arch" ]; then
		d=$(ls -A "$TMP/kernel-a11q"); mv "$TMP/kernel-a11q/$d" "$TMP/inner"; rmdir "$TMP/kernel-a11q"; mv "$TMP/inner" "$TMP/kernel-a11q"
	fi
	[ -f "$TMP/kernel-a11q/arch/arm64/configs/a11q_eur_open_defconfig" ] \
		|| echo "WARNING: a11q_eur_open_defconfig not found - is this the SM-A115F kernel?"
	# shellcheck disable=SC2086
	tar -C "$TMP" $REPRO -czf "$OUT" kernel-a11q
	echo "-> $OUT"
fi

echo
echo "Done. Your tarballs may differ byte-for-byte from the author's; update checksums with:"
echo "  pmbootstrap checksum linux-samsung-a11"
