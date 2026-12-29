# Installation guide

This guide takes you from a Galaxy A11 running Android to a Linux server you can log in to over SSH.
Each step ends with an **expected result**, so you can check your progress before moving on.

Tested device: **SM-A115F/DS**, Android 12, firmware **A115FXXU4CWC1**, unlocked bootloader, rooted with Magisk.

| Step | What | Time |
|---|---|---|
| 0 | Prepare the build machine and the phone | 30 min |
| 1 | Back up the partitions | 30–60 min |
| 2 | Get the sources | 10 min |
| 3 | Extract the WiFi firmware | 5 min |
| 4 | Build | 40–90 min |
| 5 | Flash | 10 min |
| 6 | First-time setup | 10 min |

---

## Step 0. Preparation

### 0.1. Build machine (Linux)

Tested on Ubuntu. Debian, Fedora or Arch work too. You need ~25 GB of free disk space and at least 4 GB RAM.

```sh
sudo apt install git adb heimdall-flash python3 pipx
pipx install pmbootstrap
pmbootstrap --version          # >= 3.0
```

Plug in the phone and run `adb devices` to check USB permissions. On Ubuntu, the udev rules usually come with
the `android-sdk-platform-tools-common` package.

### 0.2. Windows machine (optional, flashing only)

Step 5 (flashing) also works from Windows:

1. `heimdall.exe`: build it from https://git.sr.ht/~grimler/Heimdall, or use a prebuilt binary you trust.
2. **Zadig**: with the phone in Download mode, select the **SDM429** device (USB ID `04E8:685D`), pick the
   **WinUSB** driver and click *Install Driver*. You only do this once.

### 0.3. The phone

1. **Unlock the bootloader:** Settings → Developer options → *OEM unlocking*. Then boot into Download mode and
   long-press Vol+ to unlock. This wipes the phone.
2. **Root it with Magisk** (patch boot.img and flash it with Odin or heimdall). Root is needed for the backup and
   the firmware extraction.
3. Turn on **USB debugging**. In Magisk → Superuser, grant root to *Shell*.

**Expected result:**

```sh
adb shell su -c id
# uid=0(root) gid=0(root) ...
```

---

## Step 1. Backup (mandatory)

Linux replaces the **BOOT** and **USERDATA** partitions. Nothing else is touched, but you still need a full
backup so you can go back.

```sh
mkdir -p backup && cd backup
adb shell su -c 'ls -l /dev/block/by-name/' > partitions.txt
for p in boot recovery dtbo vbmeta efs sec_efs persist apnhlos modem param up_param; do
  adb shell su -c "dd if=/dev/block/by-name/$p of=/data/local/tmp/$p.img" && \
  adb pull /data/local/tmp/$p.img && adb shell su -c "rm /data/local/tmp/$p.img"
done
# super (several GB, holds Android's system/vendor), if you have the space:
adb shell su -c 'dd if=/dev/block/by-name/super of=/data/local/tmp/super.img' && \
  adb pull /data/local/tmp/super.img && adb shell su -c 'rm /data/local/tmp/super.img'
sha256sum *.img > SHA256SUMS
cd ..
```

- Partition names can differ a little on your phone. Check `partitions.txt` and skip any name that does not exist.
- **`efs` and `sec_efs` hold your IMEI and radio calibration.** Keep them safe. Once lost, they cannot be recovered.
- On Windows, **do not** use `adb exec-out ... > file`, because PowerShell and Git Bash corrupt binary output.
  Always `dd` on the phone first, then `adb pull`.

**Expected result:** a `backup/` folder with non-empty `.img` files and a `SHA256SUMS` file.

---

## Step 2. Get the sources

```sh
git clone https://github.com/vunamctv-dev/linux-ssA11.git
cd linux-ssA11
```

**Samsung kernel source:** go to https://opensource.samsung.com → *Mobile* and search for **SM-A115F**. Pick the
release that matches firmware **A115FXXU4CWC1** (a zip such as `SM-A115F_SWA_RR_Opensource.zip`). Unzip it and
take `Kernel.tar.gz` (~180 MB). You do not need `Platform.tar.gz`.

```sh
sh scripts/fetch-sources.sh /path/to/Kernel.tar.gz
```

The script:
1. Clones the **prima** WiFi driver from CodeLinaro (tag `LA.UM.9.6.2.c28-03900-89xx.0`), checks that it is
   version `3.0.11.85.9`, and packs it as `prima-3.0.11.85.9.tar.gz`.
2. Repacks Samsung's source as `linux-samsung-a11-A115FXXU4CWC1.tar.gz`, inside a `kernel-a11q/` directory.

**Expected result:**

```
-> pmaports/device/testing/linux-samsung-a11/prima-3.0.11.85.9.tar.gz
-> pmaports/device/testing/linux-samsung-a11/linux-samsung-a11-A115FXXU4CWC1.tar.gz
```

---

## Step 3. Extract the WiFi firmware

With the phone still on rooted Android and plugged into the build machine:

```sh
sh scripts/extract-firmware.sh
```

The script copies 14 files into `pmaports/device/testing/firmware-samsung-a11/`:

| File | Source on the phone | What it is |
|---|---|---|
| `wcnss.mdt`, `wcnss.b00…b12` | `/vendor/firmware_mnt/image/` | WiFi core firmware (WCNSS/pronto) |
| `WCNSS_cfg.dat` | `/vendor/firmware/wlan/prima/` | Driver configuration |
| `WCNSS_qcom_cfg.ini` | `/vendor/etc/wifi/` | prima driver parameters |
| `WCNSS_qcom_wlan_nv.bin`, `WCNSS_wlan_dictionary.dat` | `/mnt/vendor/persist/` | **RF calibration unique to this phone** |

**Expected result:** one line per file (14) with the start of its sha256, then a "Done" line, and no errors.

> Already wiped Android before extracting the firmware? Get the files from your backup:
> - `wcnss.*`: mount `apnhlos.img` (vfat).
> - The two `WCNSS_*` calibration files: mount `persist.img` (ext4).
> - The two config files are inside `super.img` (vendor partition).

---

## Step 4. Build

### 4.1. Initialise pmbootstrap (once)

```sh
pmbootstrap init
```

| Question | Answer |
|---|---|
| Work path | default |
| Channel | **edge** |
| Vendor / device | pick any device for now, e.g. `qemu` → `aarch64`; build.sh switches it to `samsung-a11` |
| Username | keep **`user`**, because the scripts and default configs use that name |
| User interface | **console** |
| Init / service manager | **openrc** |
| Hostname | `a11` |
| SSH keys | **y** to copy your public key into the image (recommended) |
| Timezone | anything, setup-server.sh sets it again |

### 4.2. Build

```sh
sh scripts/build.sh <password-for-the-user-account>
```

`build.sh` does six things:
1. Copies the 4 recipes from `pmaports/device/testing/` into pmbootstrap's pmaports.
2. Runs `pmbootstrap checksum`, because your tarballs and firmware differ from the author's.
3. Sets the device to `samsung-a11`, the console UI, and the extra packages (NetworkManager, iw, htop, nano…).
4. Builds `linux-samsung-a11` (gcc6, ~30–60 min), `firmware-samsung-a11`, `device-samsung-a11` and `samsung-a11-tweaks`.
5. Runs `pmbootstrap install` to create the rootfs image.
6. Runs `pmbootstrap export out`, which gives you `out/boot.img` and `out/samsung-a11.img`.

### 4.3. Check the WiFi driver (recommended)

```sh
APK=$(ls "$(pmbootstrap config work)"/packages/edge/aarch64/linux-samsung-a11-*.apk | tail -1)
rm -rf /tmp/k && mkdir -p /tmp/k && tar -xzf "$APK" -C /tmp/k 2>/dev/null
python3 tools/crccmp.py /tmp/k/usr/lib/modules-a11/wlan.ko /tmp/k/usr/share/kernel/samsung-a11/Module.symvers
```

**Expected result:** `symbols in module: 273, mismatched/missing: 0`. If any symbol mismatches, do not flash:
loading the driver would panic the kernel. See [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

The `out/` folder contains symlinks. To flash from another machine, copy the images with `cp -L out/*.img <elsewhere>/`.

---

## Step 5. Flash

> ⚠️ This step **erases Android**. Double-check your backup from step 1 first.

1. **Enter Download mode:** power the phone off completely (if it hangs, hold Vol− + Power for ~10 s). Hold
   **Vol+ and Vol−** together and plug in the USB cable. When the blue warning screen appears, press **Vol+**.
2. Flash:
   ```sh
   sh scripts/flash.sh out/boot.img out/samsung-a11.img
   # type YES to confirm
   ```
   On Windows: `heimdall.exe flash --USERDATA samsung-a11.img --BOOT boot.img`.

**Expected result:**
- The computer prints `USERDATA upload successful` and `BOOT upload successful`, and the phone reboots.
- The Samsung logo shows for a few seconds, then the display switches to the text status panel (first line
  `a11  Nura Linux`).
- The first boot can take longer, because the rootfs grows to fill the userdata partition (~23 GB).

You do not need to flash vbmeta: an unlocked bootloader accepts the boot.img. If the phone reports a verification
error, see `tools/vbmeta-disable.py`.

---

## Step 6. First-time setup

### 6.1. Connect over the USB cable

Keep the USB cable plugged into your computer. The computer sees a new USB network card (RNDIS) and gets the IP
address **172.16.42.2** automatically.

```sh
ping 172.16.42.1
scp scripts/setup-server.sh user@172.16.42.1:
ssh user@172.16.42.1                 # the password you set in step 4.2
```

> Windows may need the RNDIS driver installed by hand: Device Manager → unknown device → *Update driver* →
> *Network adapters* → *Microsoft* → *Remote NDIS Compatible Device*.

### 6.2. Run setup-server.sh

```sh
sudo sh setup-server.sh \
    --user alice --copy-keys \
    --wifi "HomeWiFi" "wifi-password" \
    --wifi "OfficeWiFi" "password2" \
    --timezone Europe/Berlin \
    --allow-users "alice user"
```

| Option | Effect |
|---|---|
| `--user NAME` | Creates an admin account (wheel group, can use sudo); the script asks for its password |
| `--password PASS` | Sets the password directly (note: it ends up in your shell history) |
| `--copy-keys` | Copies the SSH keys of `user` to the new account |
| `--wifi SSID PASS` | Saves a WiFi network; repeatable |
| `--timezone TZ` | Timezone, default `Asia/Ho_Chi_Minh` |
| `--allow-users "a b"` | Only these accounts may log in over SSH. The script refuses a list that leaves you out, so you cannot lock yourself out |

The script also sets the login name shown on the display (`/etc/conf.d/a11-screen`) and the owner of
automounted USB drives (`/etc/conf.d/a11-automount`).

**Expected result:**
- The script prints `added: HomeWiFi`.
- `ip -br addr show wlan0` shows an IP address.
- The display shows a line `wlan0  192.168…`.

### 6.3. Try SSH over WiFi

Unplug the USB cable and wait a few seconds:

```sh
ssh alice@<IP shown on the display>
```

### 6.4. Check everything

```sh
rc-status                                                   # all a11-* services "started"
sudo iptables-legacy -S INPUT                               # -P INPUT DROP + the SSH rules
cat /proc/swaps                                             # /dev/zram0 is listed
cat /sys/class/power_supply/battery/store_mode              # 1 = battery care is on
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor   # schedutil
```

Done. For day-to-day use, see [USAGE.md](USAGE.md).

---

## Updating later

**Tweaks / firmware / device packages:** rebuild on the build machine, copy the `.apk` to the phone and install it:

```sh
scp "$(pmbootstrap config work)"/packages/edge/aarch64/samsung-a11-tweaks-*.apk alice@<IP>:
ssh alice@<IP> 'sudo apk add --allow-untrusted ./samsung-a11-tweaks-*.apk'
```

**Kernel:** install the new kernel package the same way. `/boot/boot.img` is regenerated, but **the BOOT
partition is not**, so you have to write it yourself from Linux. Back it up first:

```sh
ls -l /dev/disk/by-partlabel/boot     # -> mmcblk0p62 on the SM-A115F
sudo dd if=/dev/disk/by-partlabel/boot of=/root/boot-backup.img
sudo dd if=/boot/boot.img of=/dev/disk/by-partlabel/boot bs=1M conv=fsync
sudo reboot
```

If the new kernel does not boot: enter Download mode and flash `boot-backup.img` back with heimdall (`--BOOT`).

**System software:** `sudo apk upgrade`, as on any Alpine machine.
