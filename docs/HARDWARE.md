# Hardware

Samsung Galaxy A11 SM-A115F/DS: Snapdragon 450 (msm8953, 8× Cortex-A53, up to 1.8 GHz), 3 GB RAM
(2.8 GB usable), 32 GB eMMC, 720x1560 display, 4000 mAh battery.

| Component | Status | Notes |
|---|---|---|
| 8-core CPU, cpufreq | ✅ | schedutil, 652 MHz when idle |
| RAM, zram | ✅ | zram 1.5 GB zstd |
| eMMC | ✅ | rootfs inside userdata (~23 GB) |
| Display (fb0) | ✅ | text drawn directly into the framebuffer, **no fbcon** |
| Backlight | ✅ | `/sys/class/leds/lcd-backlight` |
| Power key / Vol− (qpnp_pon), Vol+ (gpio_keys) | ✅ | the power key is handled by a11-screen |
| Vibrator | ✅ | `/sys/class/leds/vibrator` |
| Touchscreen (fts_ts) | ⚪ | driver loads, not used |
| WiFi 2.4 GHz (WCNSS/pronto) | ✅ | self-built prima 3.0.11.85.9 |
| USB gadget (RNDIS) | ✅ | 172.16.42.1 ↔ PC 172.16.42.2 |
| USB OTG host | ✅ | USB sticks, disks, USB-Ethernet, keyboards; ~22 MB/s |
| Battery, charger | ✅ | capacity/temperature/current; 60–70 % limit |
| Thermal sensors | ✅ | "apc*" thermal zones |
| microSD | ⚪ | slot present. Automount supports it (SD-type cards only, never eMMC), not tested |
| Bluetooth | ❌ | not configured |
| Audio | ❌ | no sound card |
| 4G modem, GPS | ❌ | modem kept offline |
| Camera, GPU, video (venus) | ❌ | not needed for a server |
| RTC | ❌ | not writable → swclock + NTP |

✅ works · ⚪ present but unused or untested · ❌ not working / not configured

## Measured numbers

| What | Value |
|---|---|
| Idle current | ~86 mA (~0.35 W), was ~330 mA before power tuning |
| Display on after power-up | ~10 s |
| SSH over WiFi after power-up | ~45 s |
| USB drive write / read (exFAT) | ~22 MB/s / ~14 MB/s through the filesystem, ~24 MB/s raw |
| Free RAM after boot | ~2.6 GB |

## Partitions that matter (SM-A115F)

| Partition | Device | Used for |
|---|---|---|
| boot | `mmcblk0p62` | Linux kernel + initramfs (boot.img) |
| userdata | `mmcblk0p78` | Linux root filesystem (a disk image, mounted via loop) |
| efs, sec_efs | | IMEI, never touched |
| persist, apnhlos | | WiFi calibration and firmware source, read only |

Always use `/dev/disk/by-partlabel/<name>` rather than the numbers, in case your phone differs.
