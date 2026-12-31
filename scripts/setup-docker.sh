#!/bin/sh
# setup-docker.sh - move the phone to the Docker-capable kernel (r7) and install Docker.
# Run ON THE PHONE as root, from a directory holding linux-samsung-a11-4.9.227-r7.apk.
#
#   sudo sh setup-docker.sh trial    boot r7 once from RECOVERY. BOOT is not touched. Without "keep"
#                                    within 15 min the phone reboots into the old kernel by itself.
#   sudo sh setup-docker.sh keep     (after the trial boot) stop the automatic rollback
#   sudo sh setup-docker.sh commit   install the r7 package and write it to BOOT, restore RECOVERY
#   sudo sh setup-docker.sh docker   install and configure Docker (needs r7 running)
#   sudo sh setup-docker.sh undo     put the saved BOOT, RECOVERY and wlan.ko back
#
# "trial" and "undo" need a reboot: stop your own databases and services first.
# If a trial kernel hangs: hold Vol- + Power for ~10 s. The phone then starts from BOOT (old kernel).
set -eu
[ "$(id -u)" = 0 ] || { echo "run as root (sudo)"; exit 1; }
HERE=$(cd "$(dirname "$0")" && pwd)
APK=$HERE/linux-samsung-a11-4.9.227-r7.apk
NEW=8                                   # kernel build number of pkgrel 7 ("uname -v" = #8-Nura)
S=/root/a11-r7                          # saved images and state
BOOT=/dev/disk/by-partlabel/boot; REC=/dev/disk/by-partlabel/recovery
MOD=/usr/lib/modules-a11
running() { uname -v | sed 's/^#\([0-9]*\).*/\1/'; }
sum() { sha256sum "$1" | cut -d' ' -f1; }

# write IMG PARTITION: write, then read back and compare
write() {
	n=$(stat -c %s "$1")
	[ "$n" -le "$(blockdev --getsize64 "$2")" ] || { echo "$1 is too big for $2"; exit 1; }
	dd if="$1" of="$2" bs=1M conv=fsync 2>/dev/null
	echo 3 > /proc/sys/vm/drop_caches
	[ "$(head -c "$n" "$2" | sha256sum | cut -d' ' -f1)" = "$(sum "$1")" ] || { echo "READ-BACK MISMATCH on $2"; exit 1; }
	echo "written and verified: $2"
}

# save the original partitions once, never overwrite them later
save() {
	mkdir -p $S; chmod 700 $S
	[ -f $S/boot.orig ] || { dd if=$BOOT of=$S/boot.tmp bs=1M 2>/dev/null; sync; [ "$(sum $S/boot.tmp)" = "$(sum $BOOT)" ]; mv $S/boot.tmp $S/boot.orig; }
	[ -f $S/recovery.orig ] || { dd if=$REC of=$S/recovery.tmp bs=1M 2>/dev/null; sync; [ "$(sum $S/recovery.tmp)" = "$(sum $REC)" ]; mv $S/recovery.tmp $S/recovery.orig; }
	[ -f $S/wlan.orig ] || cp $MOD/wlan.ko $S/wlan.orig
}

unpack() {
	[ -f "$APK" ] || { echo "$APK missing"; exit 1; }
	(cd "$HERE" && sha256sum -c SHA256SUMS)
	rm -rf $S/k; mkdir -p $S/k
	tar -xzf "$APK" -C $S/k 2>/dev/null || true
	[ -s $S/k/boot/vmlinuz ] && [ -s $S/k/usr/lib/modules-a11/wlan.ko ] || { echo "bad package"; exit 1; }
}

# the loader picks wlan-<build number>.ko when it exists, so both kernels keep WiFi
patch_loader() {
	grep -q 'wlan-$(uname -v' /usr/bin/a11-wifi-load && return 0
	cp /usr/bin/a11-wifi-load $S/a11-wifi-load.orig
	sed -i 's|^KO=/usr/lib/modules-a11/wlan.ko$|KO=/usr/lib/modules-a11/wlan-$(uname -v \| sed "s/^#\\([0-9]*\\).*/\\1/").ko; [ -f "$KO" ] \|\| KO=/usr/lib/modules-a11/wlan.ko|' /usr/bin/a11-wifi-load
	grep -q 'wlan-$(uname -v' /usr/bin/a11-wifi-load && sh -n /usr/bin/a11-wifi-load || { cp $S/a11-wifi-load.orig /usr/bin/a11-wifi-load; echo "loader patch failed"; exit 1; }
}

case "${1:-}" in
trial)
	command -v mkbootimg-osm0sis >/dev/null && command -v python3 >/dev/null
	cap=$(cat /sys/class/power_supply/battery/capacity); [ "$cap" -ge 30 ] || { echo "battery $cap %, charge first"; exit 1; }
	save; unpack; patch_loader
	cp $MOD/wlan.ko "$MOD/wlan-$(running).ko"
	cp $S/k/usr/lib/modules-a11/wlan.ko $MOD/wlan-$NEW.ko
	# recovery needs its own copy of the dtbo inside the image: take it from the stock recovery
	python3 - $S/recovery.orig $S/dtbo <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read()
assert d[:8] == b'ANDROID!'
size, off = struct.unpack('<IQ', d[1632:1644])
assert size and off + size <= len(d), "no recovery_dtbo"
open(sys.argv[2], 'wb').write(d[off:off+size])
PY
	. /usr/share/deviceinfo/deviceinfo
	# same command line as the running system, including the pmos_* ids added by boot-deploy
	line=$(python3 -c "
d=open('/boot/boot.img','rb').read(1632)
print((d[64:576].split(b'\0')[0]+d[608:1632].split(b'\0')[0]).decode())")
	case "$line" in *pmos_root_uuid=*) ;; *) echo "unexpected /boot/boot.img command line"; exit 1;; esac
	mkbootimg-osm0sis --kernel $S/k/boot/vmlinuz --ramdisk /boot/initramfs --dtb $S/k/boot/dtbs/samsung-a11-stock.dtb \
		--recovery_dtbo $S/dtbo --cmdline "$line" --base "$deviceinfo_flash_offset_base" \
		--kernel_offset "$deviceinfo_flash_offset_kernel" --ramdisk_offset "$deviceinfo_flash_offset_ramdisk" \
		--second_offset "$deviceinfo_flash_offset_second" --tags_offset "$deviceinfo_flash_offset_tags" \
		--dtb_offset "$deviceinfo_flash_offset_dtb" --pagesize 2048 --header_version 2 -o $S/trial.img
	write $S/trial.img $REC
	rm -f $S/keep
	cat > /etc/local.d/a11-trial.start <<EOF
#!/bin/sh
# Trial of the r7 kernel: go back to the old one unless "setup-docker.sh keep" was run.
[ "\$(uname -v | cut -d- -f1)" = "#$NEW" ] || exit 0
( sleep 900; [ -f $S/keep ] || reboot ) >/dev/null 2>&1 </dev/null &
EOF
	chmod 755 /etc/local.d/a11-trial.start; sync
	echo "Rebooting into the trial kernel. SSH back in after ~1-2 min, check: uname -v (#$NEW-Nura), then run: keep"
	sync; sleep 2
	# plain "reboot" cannot pass an argument: remount read-only, then ask the kernel for recovery
	setsid sh -c 'sleep 2; echo 1 > /proc/sys/kernel/sysrq; echo s > /proc/sysrq-trigger; sleep 1; echo u > /proc/sysrq-trigger; sleep 2
		python3 -c "import ctypes; ctypes.CDLL(None).syscall(142, 0xfee1dead, 672274793, 0xA1B2C3D4, b\"recovery\")"
		reboot -f' >/dev/null 2>&1 </dev/null &
	;;
keep)
	[ "$(running)" = $NEW ] || { echo "the running kernel is $(uname -v), not the trial one"; exit 1; }
	touch $S/keep; echo "rollback stopped. Next: commit" ;;
commit)
	[ "$(running)" = $NEW ] || { echo "run a trial first"; exit 1; }
	save; unpack
	apk add --allow-untrusted "$APK"
	[ "$(sum /boot/vmlinuz)" = "$(sum $S/k/boot/vmlinuz)" ] || { echo "/boot/vmlinuz is not r7"; exit 1; }
	# /boot/boot.img must really contain this kernel before it goes to BOOT
	python3 - /boot/boot.img /boot/vmlinuz <<'PY'
import struct, sys
d = open(sys.argv[1], 'rb').read(); k = open(sys.argv[2], 'rb').read()
n = struct.unpack('<I', d[8:12])[0]
assert d[:8] == b'ANDROID!' and n == len(k) and d[2048:2048+n] == k, "boot.img does not hold the new kernel"
assert b'pmos_root_uuid=' in d[:1632], "command line lost"
PY
	cp $S/k/usr/lib/modules-a11/wlan.ko $MOD/wlan.ko
	write /boot/boot.img $BOOT
	write $S/recovery.orig $REC
	rm -f /etc/local.d/a11-trial.start; sync
	echo "Done. Next: docker" ;;
docker)
	[ "$(running)" = $NEW ] || { echo "needs the r7 kernel"; exit 1; }
	apk add docker docker-cli-compose iptables-legacy
	# The kernel has no nf_tables. Docker gets iptables-legacy through PATH; the system links stay as they are.
	mkdir -p /usr/libexec/a11-docker
	for c in iptables ip6tables iptables-save iptables-restore ip6tables-save ip6tables-restore; do
		ln -sf /usr/sbin/xtables-legacy-multi /usr/libexec/a11-docker/$c
	done
	# runc 1.6 (Alpine edge) aborts on 4.9: its libpathrs needs newer system calls. Use runc from Alpine 3.23,
	# only for Docker, again through PATH. Run this step again to pick up 3.23 security updates.
	d=$(mktemp -d)
	apk fetch --repositories-file /dev/null -X https://dl-cdn.alpinelinux.org/alpine/v3.23/community -o "$d" runc
	tar -xzf "$d"/runc-*.apk -C "$d" usr/bin/runc 2>/dev/null || true
	"$d/usr/bin/runc" --version | head -1
	install -m 755 "$d/usr/bin/runc" /usr/libexec/a11-docker/runc
	rm -rf "$d"
	grep -q a11-docker /etc/conf.d/docker || printf '\n# iptables-legacy for Docker (kernel without nf_tables)\nexport PATH="/usr/libexec/a11-docker:$PATH"\nrc_after="a11-firewall a11-wifi"\n' >> /etc/conf.d/docker
	# 4.9 has no device controller for cgroup v2: use v1
	grep -q '^rc_cgroup_mode=' /etc/rc.conf || printf '\n# Docker on kernel 4.9 needs cgroup v1\nrc_cgroup_mode="legacy"\n' >> /etc/rc.conf
	mkdir -p /etc/docker
	[ -f /etc/docker/daemon.json ] || cat > /etc/docker/daemon.json <<'J'
{
  "firewall-backend": "iptables",
  "ip": "127.0.0.1",
  "default-network-opts": { "bridge": { "com.docker.network.bridge.host_binding_ipv4": "127.0.0.1" } },
  "log-driver": "json-file",
  "log-opts": { "max-size": "10m", "max-file": "3" },
  "live-restore": true
}
J
	rc-update add docker default
	echo "Reboot once (cgroup v1), then check: sudo docker run --rm hello-world" ;;
undo)
	[ -f $S/boot.orig ] && [ -f $S/recovery.orig ] || { echo "nothing saved in $S"; exit 1; }
	write $S/boot.orig $BOOT; write $S/recovery.orig $REC
	cp $S/wlan.orig $MOD/wlan.ko
	rm -f /etc/local.d/a11-trial.start; sync
	echo "Old kernel restored in BOOT. Reboot to use it. (The r7 package stays installed: do not write /boot/boot.img.)" ;;
*) sed -n '2,16p' "$0"; exit 1 ;;
esac
