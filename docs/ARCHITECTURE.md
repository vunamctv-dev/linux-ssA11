# Architecture

How the phone boots, and what each piece of this repository does.

## Boot chain

```
Power on
 └─ Samsung bootloader (unlocked, no verification)
     └─ BOOT partition (mmcblk0p62): boot.img header v2
         ├─ kernel 4.9.227 (Samsung source, gcc6, 2 patches)
         ├─ stock DTB (+ overlays from the stock dtbo partition)
         └─ postmarketOS initramfs
             └─ finds the "pmOS_root" image inside USERDATA (mmcblk0p78), mounts it via loop, switch_root
                 └─ OpenRC
```

Android's partitions (system/vendor in `super`, modem, efs…) are left untouched. Linux only reads the stock DTB
and the WiFi firmware that was copied into the image at build time.

## OpenRC runlevels

| Runlevel | Service | Package | Job |
|---|---|---|---|
| sysinit | udev | base | Device events; our rules: venus fix, automount, USB speed |
| boot | `a11-power` | tweaks | schedutil governor, enable CPU deep idle |
| boot | `a11-firewall` | tweaks | Load `/etc/a11-firewall/rules-v{4,6}` with iptables-legacy, before any network is up |
| boot | `swclock` | OpenRC | Restore the clock saved at shutdown (no RTC) |
| boot | `unudhcpd.rndis0` | tweaks | DHCP server on the USB cable network, gives the PC 172.16.42.2 |
| boot | sysctl | base | `60-a11-server.conf`: network hardening |
| default | `a11-screen` | tweaks | Status panel on fb0 + power key handling |
| default | `a11-wifi` | tweaks | Runs `a11-wifi-load` (firmware + `wlan.ko`), then NetworkManager connects |
| default | NetworkManager | base | WiFi, USB-Ethernet (`Wired-any` profile) |
| default | sshd | base | SSH, policy in `61-a11-ssh.conf` |
| default | chronyd | base | NTP time |
| default | `a11-zram` | tweaks | 1.5 GB zstd swap |
| default | `a11-battery` | tweaks | Battery care (store_mode) |
| default | `a11-automount` | tweaks | Mount drives that were already plugged in at boot, clean `/media` on stop |
| default | local | base | `usbnet.start`: IP address 172.16.42.1 on `rndis0` |

Services that do not work on this device are removed by the tweaks package's post-install script:
`backlight`, `nftables`, `postmarketos-zram-swap`, `swapfile`, `systemd-sysusers`, `hwclock`.

## Packages

### `device-samsung-a11`

Only `deviceinfo` and an APKBUILD. It describes the boot.img layout (header v2, pagesize 2048, base and
offsets), the stock kernel command line, the flash method (heimdall, partitions BOOT and USERDATA), and depends on
the kernel package (`linux-samsung-a11`) and `mkbootimg`. The firmware comes in through `samsung-a11-tweaks`.

### `linux-samsung-a11`

Builds Samsung's kernel source with gcc6, using:
- `config`: the kernel configuration (derived from Samsung's defconfig, with the options pmOS needs);
- `disable_skip_initramfs.patch`, `mdss-panel-to-fb-var.patch`;
- `samsung-a11-stock.dtb`: the DTB extracted from the stock boot.img;
- prima 3.0.11.85.9: built as an external module against the freshly built kernel, installed as
  `/usr/lib/modules-a11/wlan.ko`. `Module.symvers` is installed too, so `tools/crccmp.py` can check the ABI.

### `firmware-samsung-a11`

The 14 WCNSS files you extract from your phone (not in this repository), installed under `/lib/firmware` (and `/lib/firmware/postmarketos`), plus
`/usr/bin/a11-wifi-load`, which:
1. opens `/dev/wcnss_wlan` (this is what makes the kernel boot the WiFi core);
2. waits 3 s and `insmod`s `wlan.ko`;
3. writes `sta` to the `fwpath` parameter and waits up to 30 s for `wlan0`.

### `samsung-a11-tweaks`

Everything that turns the phone into a server:

| File | Installed as | Purpose |
|---|---|---|
| `a11-screen.c`, `font8x16.h` | `/usr/bin/a11-screen` | Status panel and power key (C, compiled in the package) |
| `a11-*.initd`, `*.confd` | `/etc/init.d/`, `/etc/conf.d/` | The OpenRC services above |
| `rules-v4`, `rules-v6` | `/etc/a11-firewall/` | Firewall rules |
| `a11-fw-trial` | `/usr/sbin/a11-fw-trial` | Apply rules with a 120 s automatic rollback |
| `a11-automount`, `a11-usb-perf` | `/usr/libexec/` | udev helpers |
| `99-a11-automount.rules`, `98-a11-usb-perf.rules` | `/etc/udev/rules.d/` | Call the helpers on plug/unplug |
| `60-persistent-v4l.rules` | `/etc/udev/rules.d/` | Empty file, stops the 2-minute venus wait |
| `usb-eject` | `/usr/bin/usb-eject` | Safely remove all USB drives |
| `60-a11-server.conf` | `/etc/sysctl.d/` | rp_filter, no ICMP redirects or source routing, dmesg_restrict, reboot 10 s after a panic |
| `50-a11-powerkey.conf` | `/etc/elogind/logind.conf.d/` | elogind ignores the power key |
| `61-a11-ssh.conf` | `/etc/ssh/sshd_config.d/` | SSH policy |
| `Wired-any.nmconnection` | `/etc/NetworkManager/system-connections/` | Any USB-Ethernet: DHCP, else link-local |
| `10-usbnet-unmanaged.conf` | `/etc/NetworkManager/conf.d/` | NetworkManager leaves `rndis0`/`usb0` alone |
| `usbnet.start`, `unudhcpd.rndis0.confd` | `/etc/local.d/`, `/etc/conf.d/` | USB cable network |

## Networks

```
            WiFi (wlan0) ── DHCP from your router ──┐
  USB-Ethernet (eth0) ── DHCP or 169.254.x.x ───────┼── sshd :22  (firewall: local networks only)
 USB cable (rndis0) 172.16.42.1 ↔ PC 172.16.42.2 ───┘             (cable is always trusted)
```

## Firewall design

- IPv4 and IPv6: default policy `DROP` on INPUT and FORWARD, `ACCEPT` on OUTPUT.
- Allowed in: loopback, established/related, the USB cable network, DHCP replies, rate-limited ping, ICMPv6
  (before the INVALID drop), and SSH from private address ranges only.
- SSH: at most 30 new connections per minute per source IP (hashlimit). SSH from anywhere else gets a TCP reset
  instead of a timeout, so clients fail quickly.
- The firewall starts in the `boot` runlevel, before NetworkManager, so there is never a window with the phone
  on the network and no rules loaded.

## Status panel (`a11-screen`)

A single C program with no dependencies:
- maps `/dev/fb0`, draws an 8x16 bitmap font scaled x3 into a back buffer, copies it in one go;
- every 5 s reads `/proc/stat`, `/proc/meminfo`, cpufreq, thermal zones, the battery's power_supply, the IP
  addresses (`getifaddrs`) and the WiFi signal;
- grabs the power key input device: short press toggles the backlight, a 3 s hold vibrates and runs `poweroff`;
- turns the backlight off after 2 minutes without a key press;
- reads `LOGIN_USER` from `/etc/conf.d/a11-screen` for the login hint line.
