# Day-to-day usage

## Logging in

| Path | Command |
|---|---|
| Same WiFi/LAN | `ssh <user>@<IP shown on the display>` |
| USB cable to a computer (RNDIS) | `ssh <user>@172.16.42.1` (always open, even if the firewall blocks everything else) |
| USB-Ethernet adapter | NetworkManager uses DHCP. On a direct cable without DHCP, a 169.254.x.x link-local address is used |

Root cannot log in over SSH. Use `sudo`.

Root SSH login is disabled, empty passwords are refused, and both keys and passwords are accepted
(`/etc/ssh/sshd_config.d/61-a11-ssh.conf`). To allow keys only, add `PasswordAuthentication no` in a new drop-in
file, for example `/etc/ssh/sshd_config.d/50-keys-only.conf` (it must sort before `61-a11-ssh.conf`, because sshd keeps the first value it reads), then run `sudo rc-service sshd restart`. Keep a
session open while you test.

## Display and power key

- Press the power key: the display turns off or on. The display also turns off by itself after 2 minutes.
- Hold the power key for 3 seconds: the phone vibrates, shows "Dang tat may..." ("shutting down"), and powers off.
- The login name shown on the display: `LOGIN_USER=` in `/etc/conf.d/a11-screen`, then
  `sudo rc-service a11-screen restart`.

The status panel labels are Vietnamese without diacritics: *Pin* = battery, *Dang nhap* = log in.

## WiFi

```sh
sudo nmcli device wifi connect "<SSID>" password "<password>"   # add a network
nmcli connection show                                           # saved networks
nmcli device wifi list                                          # networks in range
sudo nmcli connection delete "<SSID>"                           # forget a network
```

Only 2.4 GHz networks are supported. Saved networks reconnect at boot automatically.

## USB drives (OTG)

Plug in a drive and it is mounted at `/media/<LABEL>`, and, for FAT/exFAT/NTFS, owned by the account in `MOUNT_USER=`
(`/etc/conf.d/a11-automount`).

- Supported filesystems: exFAT, FAT32, NTFS (ntfs-3g), ext4, f2fs.
- Before unplugging: `sudo usb-eject`. It unmounts every USB drive (`sd*`) and detaches it from the system. Its messages are
  Vietnamese without diacritics ("da thao an toan, co the rut ra" = safely removed, you can unplug it).
- Log: `/var/log/a11-automount.log`.
- The internal eMMC is never automounted.
- A 2.5" hard disk may need a powered USB hub, because the OTG port only supplies about 500 mA.

## Firewall

The rules are in `/etc/a11-firewall/rules-v4` and `rules-v6`. By default all inbound connections are dropped.
The only things allowed in are SSH from local networks (192.168/16, 10/8, 172.16/12, 169.254/16, fe80::/10,
fc00::/7), ping, DHCP and ICMPv6. The USB cable network is trusted.

To open another port, for example web port 80:

```sh
sudo nano /etc/a11-firewall/rules-v4      # add before COMMIT:  -A INPUT -p tcp --dport 80 -j ACCEPT
sudo sh -c 'setsid nohup a11-fw-trial </dev/null >/dev/null 2>&1 &'
# open a NEW SSH session to test. If you can still get in:
sudo touch /run/fw-ok                      # without confirmation within 120 s, the firewall opens up again
```

`a11-fw-trial` is the anti-lockout mode: if you do not confirm within 120 s, the firewall is stopped (everything open) until you fix the rules and start it again.
Its log is in `/run/fw-trial.log`. Do the same in `rules-v6` for IPv6.

The kernel has no nftables, so you must use `iptables-legacy`. The plain `iptables` command does not work.

```sh
sudo iptables-legacy -S INPUT          # current rules
sudo iptables-legacy -L INPUT -v -n    # with packet counters
```

## Battery

By default the charge is held at 60–70 % while the phone stays plugged in (Samsung's store_mode, charge
current ≤ 500 mA). Above 70 % with the charger plugged in, the phone reports "Discharging". That is normal.

To charge to 100 %: set `BATTERY_PROTECT=no` in `/etc/conf.d/a11-battery`, then
`sudo rc-service a11-battery restart`.

```sh
cat /sys/class/power_supply/battery/capacity     # %
cat /sys/class/power_supply/battery/status       # Charging / Discharging / Not charging
cat /sys/class/power_supply/battery/temp         # tenths of a degree C
```

## Performance and power

- `a11-power`: schedutil governor and CPU deep idle (lpm). When idle, the CPU runs at 652 MHz.
- While any USB device is plugged in, `a11-usb-perf` turns deep idle off. Otherwise USB runs at about 5 MB/s
  instead of about 24 MB/s.
- zram: 1.5 GB, zstd (`/etc/conf.d/a11-zram`).
- Idle draw: ~86 mA (~0.35 W).

## Time

The timezone is set by setup-server.sh. To change it:

```sh
sudo ln -sf /usr/share/zoneinfo/Europe/Berlin /etc/localtime
echo Europe/Berlin | sudo tee /etc/timezone
```

Time is kept by chrony (NTP) and saved at shutdown by swclock, because the phone has no usable RTC. If the
clock is wrong after a long power-off, it is fixed as soon as the network is up.

## Software

It is an ordinary Alpine system (edge) with postmarketOS repositories:

```sh
sudo apk update && sudo apk upgrade
sudo apk add nginx python3 ...
sudo rc-update add <service> default  # start a service at boot
sudo rc-service <service> start
```

Remember to open the firewall for any service that listens on the network.

## Docker

Needs kernel package r7 or newer (`uname -v` shows `#8-Nura` or higher). Do not just `apk add docker`: use
`scripts/setup-docker.sh`, which also sets up what this old kernel needs.

```sh
# in one directory on the phone: setup-docker.sh, linux-samsung-a11-4.9.227-r7.apk, SHA256SUMS
sudo sh setup-docker.sh trial     # boots r7 once from RECOVERY; goes back by itself after 15 min
sudo sh setup-docker.sh keep      # it works: stop the rollback
sudo sh setup-docker.sh commit    # write r7 to BOOT, restore RECOVERY
sudo sh setup-docker.sh docker    # install Docker, then reboot
sudo sh setup-docker.sh undo      # back to the saved kernel
```

- **Published ports bypass the firewall** in `/etc/a11-firewall` (Docker adds its own rules). So ports are bound to
  127.0.0.1 by default (`/etc/docker/daemon.json`). To open one to the network, write the address:
  `-p 0.0.0.0:80:80`.
- `rc-service a11-firewall restart` also drops Docker's rules: run `sudo rc-service docker restart` after it.
- Not available: CPU quotas (`--cpus`, compose `cpus`), block I/O limits, swarm/overlay networks, user namespaces.
- runc comes from Alpine 3.23, not edge. Run `setup-docker.sh docker` again now and then for its security updates.
- Charging has not been tested on r7 yet (the charger config is unchanged from r6). Check it after switching; `undo` goes back.

## Logs

- Boot: `/var/log/rc.log`.
- Kernel: `sudo dmesg`.
- WiFi: `sudo dmesg | grep -i -E "wcnss|wlan"`.
- USB automount: `/var/log/a11-automount.log`.
- Services: `rc-status`.
