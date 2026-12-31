# Technical notes: the traps we hit

These are the problems found while porting, and why the code looks the way it does.

## WiFi: Samsung's module never matches the ABI

- Loading Samsung's own `pronto_wlan.ko` (even with `insmod -f`) panics the kernel: *Unable to handle kernel
  paging request*.
- The kernel source Samsung publishes **differs** from what they actually build. Android's `/proc/config.gz`
  has options that do not exist in the source (SEC_MM, KSWAPD_CPU, SGL_ALLOC, CRYPTO_ACOMP2,
  USB_F_SS_MON_GADGET…), so the symbol CRCs always differ. Even with the config matched as closely as possible,
  81 of 279 symbols still mismatched.
- The fix: build **prima 3.0.11.85.9** (the exact version Samsung ships) from CodeLinaro, tag
  `LA.UM.9.6.2.c28-03900-89xx.0`, in the same build as the kernel. Result: 273 symbols, 0 mismatched
  (`tools/crccmp.py`).
- The source directory must be named `qcom-opensource-prima`: Kbuild turns on `WLAN_OPEN_SOURCE` when it sees
  "opensource" in the path.
- The kernel only boots the WCNSS core when userspace **opens** `/dev/wcnss_wlan` (on Android, wcnss-service
  does this). `a11-wifi-load` keeps the fd open, waits 3 s, runs `insmod`, then writes `sta` to `fwpath`.
- `wlan.ko` lives in `/usr/lib/modules-a11/`, not `/lib/modules/<kver>/`. If that directory exists, mkinitfs
  expects `modules.dep` and a default module list, which this all-built-in kernel does not have.

## Display: fbcon must not be used

- Panel: txd13 ft8165, 720x1560, video mode, MDSS fb0 at 32 bpp.
- Attaching fbcon (`FBIOPUT_CON2FBMAP`) **hard-locks the phone**: fbcon holds the console lock while MDSS waits
  for a commit forever.
- So `a11-screen` draws text straight into `/dev/fb0`: an 8x16 font scaled x3, double buffered, one unblank +
  pan at start. The panel runs in video mode, so writing to memory is enough to show it.
- The power key is on `qpnp_pon`. `a11-screen` grabs that device (EVIOCGRAB), so elogind is told to ignore the
  power key (`50-a11-powerkey.conf`).

## Slow boot (~2 minutes)

udev's `v4l_id` opens the venus video node, which makes the kernel wait for the `venus.mdt` firmware (missing)
until it times out. The fix: an empty `/etc/udev/rules.d/60-persistent-v4l.rules` overrides the stock rule.
The display now comes up after about 10 s.

## Clock

- The phone has no usable RTC: `hwclock` reads back 1973 or 2019 and cannot write.
- It is replaced by `swclock`, which saves the time at shutdown in `/var/lib/misc/openrc-shutdowntime`.
  chrony (included in postmarketOS) comes with `makestep 1 -1`, so the time is corrected as soon as the network
  is up.
- Trap: OpenRC ignores services created while the clock was wrong. Fix: `touch` the init file, then
  `rc-update -u`.
- Trap: running `swclock` while the system is up moves the clock backwards. Fix: `rc-service chronyd restart`.

## Power saving and USB

- The stock cmdline contains `lpm_levels.sleep_disabled=1`. Android normally clears this flag after boot.
  `a11-power` writes 0 and sets the schedutil governor: idle current drops from about 330 mA to about 86 mA.
- With CPU deep idle on, USB host speed drops to about 5 MB/s (instead of 24 MB/s) because of interrupt latency.
  `a11-usb-perf` (called from udev) turns deep idle off while any USB device is plugged in, and back on when the
  last one is removed.
- Suspend is not used, because it would drop SSH.

## Network and security

- The kernel has **no nf_tables**: the `nftables` service always fails. Use `iptables-legacy`; the plain
  `iptables` command points to the nft backend and does not work.
- There is no `xt_recent`. SSH rate limiting uses `hashlimit`: 30 new connections per minute per IP.
- ICMPv6 must be ACCEPTed **before** the DROP INVALID rule. On 4.9, neighbour discovery packets are classed as
  INVALID, and IPv6 breaks without this.
- NetworkManager keyfiles must say `ipv4.link-local=4`. The string `fallback` is ignored without any error.
- `PerSourcePenalties` (OpenSSH ≥ 9.8, on by default) can temporarily block your own IP after failed logins.
  The USB cable network is exempt, so it always works as a recovery path.
- A `Match` block inside an sshd drop-in file only applies within that file.

## zram

The stock `postmarketos-zram-swap` service calls `modprobe zram` under `set -e`. zram is built in and there is
no `/lib/modules`, so `modprobe` fails and the script stops. `a11-zram` uses `zramctl` directly. On stop, it
resets the device through sysfs (`echo 1 > /sys/block/zramN/reset`), because `zramctl -r` also hot-removes the
device node.

## Battery

The `smb5-lib.c` driver (Huaqin/Samsung) has a `store_mode`: at ≥ 70 % it cuts input power (USB suspend),
below 60 % it charges again, and it sets the charge current (FCC) to 500 mA. The driver resets the value at
every boot, so `a11-battery` writes it again.

## USB automount

- udev on this system (systemd-udevd 251) runs in the same mount namespace as init, so a mount made from a udev
  rule is visible system-wide. The work is done in a detached helper (`a11-automount`) so udev is never blocked.
- exFAT is mounted with `-t sdfat` (Samsung's in-kernel driver). NTFS uses ntfs-3g.
- Only `sd*` disks and SD-type MMC cards are ever mounted. The internal eMMC, any disk backing a loop device (the
  rootfs) and any disk with holders are refused.
- Stale mount directories under `/media` are removed on stop and empty ones are reused, so a drive keeps its
  `/media/<LABEL>` path across reboots.

## Partitions (SM-A115F)

BOOT = `mmcblk0p62` (64 MB), recovery p61, dtbo p27, vbmeta p17, userdata p78 (Linux rootfs, loop).
From Linux itself, BOOT can be written with `dd`, without Download mode.

## Bootloader

- boot.img header v2, pagesize 2048, base 0x80000000. It uses the **stock DTB** (`samsung-a11-stock.dtb`, taken
  from the A115FXXU4CWC1 boot.img) so the bootloader can still apply the overlays in the stock dtbo partition.
- `disable_skip_initramfs.patch`: makes the kernel use the ramdisk, which Samsung skips when `skip_initramfs`
  is set.
- `mdss-panel-to-fb-var.patch` (Ion Agorria, widely used in pmaports): on unblank, it also updates
  `fb_info->mode` and the modelist from the panel timings, so the fb0 video mode is reported correctly.

## Docker on 4.9

- Kernel r7 turns on: SYSVIPC, POSIX_MQUEUE, IPC_NS, PID_NS, CGROUP_PIDS, CGROUP_DEVICE, VETH, BRIDGE_NETFILTER (built in),
  VLAN filtering, xt_addrtype, ip_set + xt_set (required by Docker >= 28), IPv6 masquerade. These change `task_struct` and
  `sk_buff`, so `wlan.ko` must come from the same build.
- CFS_BANDWIDTH cannot be enabled together with SCHED_WALT, hence no `--cpus`.
- cgroup v2 on 4.9 has no device control (BPF_CGROUP_DEVICE is 4.15): OpenRC runs in `legacy` mode (cgroup v1). Docker
  supports v1 until at least May 2029.
- runc 1.6 from Alpine edge aborts (*at least one candidate /proc/thread-self path should work*): libpathrs needs newer
  system calls. runc 1.4.5 (Alpine 3.23), runc 1.3.7 and crun 1.31 all start a container on this kernel.
- `/usr/libexec/a11-docker` holds that runc and the iptables-legacy links. It is first in PATH for the docker service only.
- containerd logs one *failed to ensure the kernel supports pidfd* error at start. It is harmless.
- Trial boots: an image in RECOVERY needs the recovery_dtbo of the stock recovery. `reboot(RESTART2, "recovery")` boots
  it once, a normal reboot returns to BOOT.
- The kernel also boots in QEMU (`-M virt,virtualization=on`) when built with virtio and PL011 and started with
  `initcall_blacklist=sec_debug_summary_init`. Useful for testing before touching the phone.
