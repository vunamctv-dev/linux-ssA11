# Troubleshooting

When something is wrong, the USB cable is your way back in: `ssh <user>@172.16.42.1` works even when the
firewall, WiFi or SSH penalties block every other path.

## Build

**`pmbootstrap checksum` or the build complains about missing files**
Run `scripts/fetch-sources.sh` and `scripts/extract-firmware.sh` first. The tarballs and the 14 firmware files
must be in the package folders.

**prima build fails, or `WLAN_OPEN_SOURCE` errors**
The prima source directory must be named `qcom-opensource-prima`. `fetch-sources.sh` does this for you; do not
repack the tarball by hand.

**`crccmp.py` reports mismatched symbols**
The `wlan.ko` was not built against this kernel. Rebuild both together (`pmbootstrap build --force
linux-samsung-a11`). Never use Samsung's `pronto_wlan.ko` or `insmod -f`: the kernel will panic.

**"pkgdesc is too long" or other APKBUILD lint errors**
You edited an APKBUILD. abuild limits pkgdesc to 128 characters.

## Flashing

**heimdall: "Failed to detect compatible download-mode device"**
The phone is not in Download mode, or (on Windows) the WinUSB driver is not installed with Zadig. On Linux, try
`sudo` or check your udev rules.

**heimdall hangs on "Initialising protocol"**
Unplug, reboot into Download mode, and retry. Use a USB 2.0 port or a different cable if it keeps happening.
Do not use `--resume`.

**The phone boots to the Samsung logo and stops**
Usually a bad boot.img. Flash a known-good `boot.img` (or your backup) with `heimdall flash --BOOT`. To get to
Download mode from a hung phone: hold Vol− + Power for ~10 s until it restarts, then immediately hold Vol+ and
Vol− with the cable plugged in.

**"Verification failed" / AVB error**
The bootloader is not unlocked, or vbmeta enforces verification. Unlock the bootloader; as a last resort see
`tools/vbmeta-disable.py`.

## After boot

**The display stays black**
Press the power key: the panel turns off after 2 minutes. If it stays black, connect over the USB cable and run
`rc-service a11-screen status` and `sudo dmesg | grep -i mdss`.

**Boot takes ~2 minutes**
`/etc/udev/rules.d/60-persistent-v4l.rules` is missing (it must exist and contain no rules). Reinstall
`samsung-a11-tweaks`.

**No IP on the USB cable**
On the PC, check for a new network adapter (RNDIS). Windows may need the *Remote NDIS Compatible Device* driver.
If the PC got no address, set it by hand: `172.16.42.2/16`.

## WiFi

**`wlan0` does not appear**
```sh
sudo dmesg | grep -i -E "wcnss|pil|wlan"
ls /lib/firmware/wcnss.* /lib/firmware/wlan/prima/
```
- `pil: ... failed to load firmware`: the firmware files are missing or wrong, extract them again.
- `/dev/wcnss_wlan missing`: wrong kernel or DTB.
- `insmod failed`: check `tools/crccmp.py` (see Build).

These messages come from `a11-wifi-load`; the service hides them, so run `sudo a11-wifi-load` by hand to see them.

**`wlan0` exists but does not connect**
Only 2.4 GHz is supported. Check `nmcli device wifi list`, then reconnect with
`sudo nmcli device wifi connect "<SSID>" password "<password>"`.

**WiFi reconnects but the IP changed**
Give the phone a fixed DHCP lease in your router. The current IP is always shown on the display.

## SSH

**"Connection refused" or "Connection reset" from the network**
The firewall only allows SSH from private ranges (192.168/16, 10/8, 172.16/12, 169.254/16, fe80::/10,
fc00::/7). Connections from a public IP or through some VPNs are reset on purpose.

**Login worked before, now the connection is dropped right away**
OpenSSH's `PerSourcePenalties` may be blocking your IP after failed attempts. Wait a few minutes, or log in over
the USB cable (always exempt).

**"Permission denied" for a user that exists**
If you used `--allow-users`, only those accounts may log in: check `AllowUsers` in
`/etc/ssh/sshd_config.d/`. Root login is always disabled.

**Host key warning after reflashing**
Expected: a new install has new host keys. Remove the old entry with `ssh-keygen -R <IP>`.

## Firewall

**I locked myself out after editing the rules**
If you applied them with `a11-fw-trial` and did not `touch /run/fw-ok`, the firewall is stopped (all open) after 120 s, so you can get back in and fix the rules. If you
restarted `a11-firewall` directly, use the USB cable (always accepted) and fix
`/etc/a11-firewall/rules-v4`.

**`iptables: ... Failed to initialize nft`**
Use `iptables-legacy`. The kernel has no nf_tables.

## USB drives

**The drive is not mounted**
```sh
cat /var/log/a11-automount.log
lsblk -f
```
- Unknown filesystem: only exFAT, FAT32, NTFS, ext4 and f2fs are mounted.
- A hard disk that clicks or disconnects: not enough power, use a powered hub.

**USB is slow (~5 MB/s)**
`a11-usb-perf` should turn CPU deep idle off while a device is plugged in. Check
`cat /sys/module/lpm_levels/parameters/sleep_disabled` (should be `1` while a USB device is attached).

**"is busy" when ejecting**
A shell or program still uses the drive. `cd` out of `/media/...`, close the files, and retry `sudo usb-eject`.

## Clock

**Time is wrong after boot**
It is corrected when the network comes up (chrony). If it stays wrong: `sudo rc-service chronyd restart` and
`chronyc tracking`. Never run `swclock` by hand on a running system: it moves the clock backwards.

## Battery

**Battery stays at ~70 % and shows "Discharging" while plugged in**
That is battery care working. See [USAGE.md](USAGE.md#battery) to charge to 100 %.

## Getting more information

```sh
cat /var/log/rc.log        # boot log of every service
rc-status -a               # state of all services
sudo dmesg | tail -100     # kernel messages
```
