# linux-ssA11: turn a Samsung Galaxy A11 into a Linux server

This project **completely replaces Android** on a **Samsung Galaxy A11 (SM-A115F/DS, Snapdragon 450)** with
**Linux (postmarketOS / Nura, Alpine-based)** and turns the phone into a **headless console server** that runs
24/7 and draws about **0.35 W when idle**. You manage it over SSH: WiFi, LAN, a USB-Ethernet adapter, or the USB
cable to your PC. There is no graphical interface. The display shows a live server status panel.

---

## Contents

1. [Why](#why)
2. [What works](#what-works)
3. [How it is built](#how-it-is-built)
4. [Requirements](#requirements)
5. [Quick start](#quick-start)
6. [After installation](#after-installation)
7. [Repository layout](#repository-layout)
8. [What is not in this repository](#what-is-not-in-this-repository)
9. [FAQ](#faq)
10. [License](#license)

Detailed documentation:

| Document | Contents |
|---|---|
| [docs/INSTALL.md](docs/INSTALL.md) | Step-by-step install: backup, sources, firmware, build, flash, first setup |
| [docs/USAGE.md](docs/USAGE.md) | Day-to-day use: login, WiFi, USB drives, firewall, battery, updates |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | How the phone boots and what every component does |
| [docs/HARDWARE.md](docs/HARDWARE.md) | Hardware support table |
| [docs/TECHNICAL-NOTES.md](docs/TECHNICAL-NOTES.md) | The traps we hit and how they were solved |
| [docs/TROUBLESHOOTING.md](docs/TROUBLESHOOTING.md) | Common problems and fixes |
| [docs/RESTORE-ANDROID.md](docs/RESTORE-ANDROID.md) | Going back to Android |

---

## Why

An old phone already comes with an 8-core CPU, 3 GB RAM, 32 GB storage, WiFi, and a battery that works as a
built-in UPS. That is a great little server: almost no power, no noise, tiny. But Android is not a server OS.
Termux or chroot setups still run on top of Android, which kills background processes and wastes resources.

This project removes Android and runs real Linux:

- OpenRC and Alpine's `apk`, so every Alpine/postmarketOS package is available.
- Boots straight into Linux, joins WiFi, and starts SSH on its own.
- Tuned for 24/7 operation: power saving, 60–70 % battery charge limit, firewall, USB drive automount.

The Galaxy A11 has no official postmarketOS port, so this one uses **Samsung's own 4.9.227 kernel** (a
"downstream" kernel), rebuilt from Samsung's published source.

## What works

| Feature | Status | Details |
|---|---|---|
| Boot straight into Linux | ✅ | Display after ~10 s, SSH over WiFi after ~45 s |
| WiFi 2.4 GHz | ✅ | Self-built Qualcomm prima 3.0.11.85.9 driver, ABI-matched to the kernel, autoconnects at boot |
| SSH over WiFi/LAN | ✅ | Accepted from local networks only, the Internet is blocked |
| SSH over the USB cable | ✅ | USB RNDIS: phone 172.16.42.1, PC gets 172.16.42.2 |
| SSH over a USB-Ethernet adapter | ✅ | DHCP, or a 169.254.x.x link-local address on a direct cable |
| Status panel on the display | ✅ | Time, uptime, CPU %, clock speed, temperature, RAM, battery, IPs, WiFi |
| Power key | ✅ | Press: display off/on. Hold 3 s: vibrate and power off |
| Power saving | ✅ | schedutil governor + CPU deep idle: ~86 mA idle (was ~330 mA) |
| Firewall | ✅ | iptables-legacy, drops all inbound traffic except local SSH, with an anti-lockout trial mode |
| Docker | ✅ | Kernel r7 + `scripts/setup-docker.sh`: Docker 29, compose, builds, networks. No `--cpus` limits, see [USAGE](docs/USAGE.md#docker) |
| zram | ✅ | 1.5 GB compressed swap (zstd) |
| Battery care | ✅ | Holds the charge at 60–70 % while always plugged in, charge current ≤ 500 mA |
| USB OTG | ✅ | Automounts USB sticks/disks: exFAT, FAT32, NTFS, ext4, f2fs; ~22 MB/s |
| Clock | ✅ | No usable RTC → time saved at shutdown + NTP (chrony) |
| Audio, camera, 4G modem, Bluetooth, GPU | ❌ | Not needed for a server, not configured |

The status panel (large font, refreshed every 5 seconds). Its labels are Vietnamese without diacritics, for
example *Pin* = battery, *Dang nhap* = log in:

```
a11  Nura Linux
2026-12-29 08:16:45
Uptime 0d 02:13
CPU 3%  652MHz  27C
RAM 171/2815 MB
Pin 68% Not charging 25.0C
------------------------------
wlan0   192.168.x.x
rndis0  172.16.42.1
WiFi <SSID> -59dBm
------------------------------
Dang nhap: ssh <user>@<IP>
```

## How it is built

```
Samsung bootloader (unlocked)
  └─ BOOT partition: boot.img (kernel 4.9.227 + postmarketOS initramfs + stock DTB)
       └─ the initramfs finds the root filesystem inside USERDATA (a disk image, mounted via loop)
            └─ OpenRC
                 ├─ sysinit: udev (custom rules: venus fix, USB automount, fast USB)
                 ├─ boot:    a11-power (power saving) · a11-firewall · swclock · unudhcpd (USB cable DHCP)
                 └─ default: a11-screen · a11-wifi → NetworkManager · sshd · chronyd · local (USB cable IP)
                             a11-zram · a11-battery · a11-automount
```

There are four pmbootstrap packages (recipes) in `pmaports/device/testing/`:

| Package | Role |
|---|---|
| `device-samsung-a11` | Device description: boot.img format (header v2, offsets), stock cmdline, flash method (heimdall) |
| `linux-samsung-a11` | Builds Samsung's kernel with gcc6, 2 patches, the stock DTB, and the WiFi driver `wlan.ko` in the same build |
| `firmware-samsung-a11` | WCNSS WiFi firmware extracted from your own phone, plus the `a11-wifi-load` script |
| `samsung-a11-tweaks` | Everything that makes it a server: panel, power key, WiFi autostart, power saving, firewall, zram, battery, USB, SSH |

Full explanation: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Requirements

**Phone**
- Samsung Galaxy A11 **SM-A115F** (the Snapdragon 450 model). Tested on Android 12 firmware **A115FXXU4CWC1**.
- **Unlocked bootloader** (OEM unlock). The phone will be wiped.
- **Root (Magisk)** while it still runs Android, to make backups and extract the WiFi firmware.
- A USB cable, and an OTG adapter if you want to plug in USB drives.

**Build machine**
- Linux x86_64 (tested on Ubuntu), ~25 GB free disk, ≥ 4 GB RAM. The kernel build takes ~30–60 minutes.
- `pmbootstrap` ≥ 3.x, `git`, `adb`, `heimdall-flash`, `python3`.
- Samsung kernel source: the `SM-A115F_..._Opensource` zip → `Kernel.tar.gz` from
  [opensource.samsung.com](https://opensource.samsung.com) (free account required).

Flashing also works from Windows with `heimdall.exe` and the Zadig WinUSB driver.

## Quick start

> ⚠️ **Android and all data on the phone will be erased.** Back up every partition first (docs/INSTALL.md, step 1).
> `efs`/`sec_efs` hold your IMEI. If you lose them, they are gone for good.

```sh
# 1. Get the repository
git clone https://github.com/vunamctv-dev/linux-ssA11.git && cd linux-ssA11

# 2. Samsung kernel source + prima WiFi driver (prima is cloned from CodeLinaro automatically)
sh scripts/fetch-sources.sh ~/Downloads/Kernel.tar.gz

# 3. WiFi firmware from YOUR phone (rooted stock Android, USB debugging on)
sh scripts/extract-firmware.sh

# 4. Build (first time: pmbootstrap init, UI "console", keep the default user name "user")
pmbootstrap init
sh scripts/build.sh <password-for-user>

# 5. Download mode (power off → hold Vol+ and Vol− → plug in USB → press Vol+), then flash
sh scripts/flash.sh out/boot.img out/samsung-a11.img

# 6. Keep the USB cable plugged into your PC, then run the first-time setup
scp scripts/setup-server.sh user@172.16.42.1:
ssh user@172.16.42.1
sudo sh setup-server.sh --user <name> --copy-keys --wifi "<SSID>" "<wifi-password>" --timezone Europe/Berlin
```

Unplug the cable. The display shows the WiFi IP, so from now on use `ssh <name>@<IP>`.
Every step with its expected output is in [docs/INSTALL.md](docs/INSTALL.md).

> Don't want to build? Same model (SM-A115F): see [Prebuilt kernel](#prebuilt-kernel-no-build-needed).

## After installation

| Task | Command |
|---|---|
| Log in | `ssh <user>@<IP>`, or over the cable `ssh <user>@172.16.42.1` |
| Add a WiFi network | `sudo nmcli device wifi connect "<SSID>" password "<password>"` |
| USB drive | Plug it in → `/media/<LABEL>`. Before unplugging: `sudo usb-eject` |
| Open a firewall port | Edit `/etc/a11-firewall/rules-v4`, test it with `a11-fw-trial` |
| Charge to 100 % | `BATTERY_PROTECT=no` in `/etc/conf.d/a11-battery` |
| Install software | `sudo apk add <package>` (Alpine edge + postmarketOS repositories) |
| Power off | Hold the power key for 3 s, or `sudo poweroff` |

Details: [docs/USAGE.md](docs/USAGE.md).

## Repository layout

```
pmaports/device/testing/
├── device-samsung-a11/      deviceinfo
├── linux-samsung-a11/       APKBUILD, kernel config, 2 patches, stock DTB
├── firmware-samsung-a11/    APKBUILD, a11-wifi-load       (firmware itself: extract it, not shipped)
└── samsung-a11-tweaks/      APKBUILD + 29 config/source files:
      a11-screen.c             status panel + power key (C, draws directly into /dev/fb0)
      a11-*.initd / .confd     OpenRC services: screen, wifi, power, firewall, zram, battery, automount
      rules-v4, rules-v6       iptables firewall rules
      a11-automount, a11-usb-perf, usb-eject, *.rules   USB automount + full USB speed
      61-a11-ssh.conf          SSH policy
      60-a11-server.conf       network-hardening sysctl
      Wired-any.nmconnection, usbnet.start, ...         Ethernet / USB cable networking
scripts/
├── fetch-sources.sh         prepare the kernel + prima source tarballs
├── extract-firmware.sh      copy the WiFi firmware off the phone (adb, root)
├── build.sh                 build everything with pmbootstrap → out/
├── flash.sh                 flash BOOT + USERDATA with heimdall
└── setup-server.sh          runs ON the phone: admin user, WiFi, timezone, SSH allow list
tools/
├── crccmp.py                check that a kernel module matches the kernel ABI (symbol CRCs)
└── vbmeta-disable.py        disable AVB verification (normally not needed)
docs/                        detailed documentation
```

## What is not in this repository

| Item | Why | How to get it |
|---|---|---|
| WiFi firmware (`wcnss.*`, `WCNSS_*`) | Proprietary Qualcomm/Samsung files, not redistributable; also contain per-device RF calibration | `scripts/extract-firmware.sh` |
| Samsung kernel source (~180 MB) | GitHub's 100 MB file limit | opensource.samsung.com → `fetch-sources.sh` |
| prima source | Taken straight from upstream | `fetch-sources.sh` clones it from CodeLinaro |
| boot.img / rootfs images | You build them | `build.sh`, or ask for the [prebuilt kernel](#prebuilt-kernel-no-build-needed) |

### Prebuilt kernel (no build needed)

Building the kernel takes a Linux machine and 30–60 minutes. If you have the **same model, SM-A115F**, the project
owner can send you the kernel that already runs on the test phone: a ready-to-flash `boot.img` plus the kernel and
WiFi-driver `.apk` packages.

To ask for it, [open an issue](https://github.com/vunamctv-dev/linux-ssA11/issues/new?title=Request%3A%20prebuilt%20kernel)
or contact [@vunamctv-dev](https://github.com/vunamctv-dev). Include:

- your exact model (Settings → About phone, e.g. `SM-A115F/DS`)
- your firmware build (e.g. `A115FXXU4CWC1`)

The package contains **only** the kernel. You still have to back up your own `efs`/`sec_efs` partitions and
extract the WiFi firmware from your own phone with `scripts/extract-firmware.sh`. Never flash `efs`, `modemst`
or `persist` images taken from another phone: that copies its IMEI onto yours.

## FAQ

**Does it work on other A11 variants (SM-A115M, A115U…)?**
Not tested. Variants with the same Snapdragon 450 might work, but they need the matching DTB and kernel source.

**Is there a graphical desktop?**
No. The display driver (MDSS) hard-locks when fbcon is attached, so the panel is drawn directly into the
framebuffer. This is a server, managed over SSH.

**What can I run on it?**
Anything a small Linux server does: web server, file server (USB disk), Home Assistant, Pi-hole, bots,
monitoring, VPN, cron jobs… It has 8× Cortex-A53 cores and 3 GB RAM.

**Is it safe to keep it plugged in forever?**
Battery care holds the charge at 60–70 % and limits the charge current, which keeps the battery from aging or
swelling. The battery also keeps the server running through power cuts. Check it with
`cat /sys/class/power_supply/battery/capacity`.

**Can I go back to Android?**
Yes, if you kept your backups. See [docs/RESTORE-ANDROID.md](docs/RESTORE-ANDROID.md).

**Does 4G / the SIM work?**
No. The modem is kept offline.

## License

- Scripts, documentation, configuration and recipes: **MIT** (see [LICENSE](LICENSE)).
- **GPL-2.0-only** (see [LICENSE.GPL-2.0](LICENSE.GPL-2.0)): the kernel patches in `linux-samsung-a11/`,
  `samsung-a11-tweaks/a11-screen.c` and `font8x16.h` (font taken from the Linux kernel). The Samsung kernel and
  prima keep their original GPL-2.0 license.
- The firmware belongs to its owners (Qualcomm/Samsung) and is not part of this repository.

No warranty. You are responsible for your own device.
