# Cài đặt đầy đủ

Thiết bị đã thử: **SM-A115F/DS**, firmware Android 12 **A115FXXU4CWC1**, bootloader đã mở khoá, đã root bằng Magisk.
Firmware khác có thể cần DTB/config khác.

## 0. Chuẩn bị

- Máy build: Linux x86_64 (đã dùng Ubuntu), ~25 GB trống. `pipx install pmbootstrap` (≥ 3.x),
  `apt install heimdall-flash adb git`.
- Điện thoại: bootloader **đã mở khoá** (OEM unlock), root (Magisk) để trích firmware và sao lưu.
- Windows cũng nạp được: `heimdall.exe` (build từ mã nguồn https://git.sr.ht/~grimler/Heimdall) và Zadig
  → chọn thiết bị **SDM429** (04E8:685D, lúc ở Download mode) → driver **WinUSB**.

## 1. Sao lưu (bắt buộc)

Khi Android còn chạy, có root:

```sh
adb shell su -c 'ls -l /dev/block/by-name/'          # danh sách phân vùng
# với mỗi phân vùng (trừ userdata/super nếu thiếu chỗ):
adb shell su -c 'dd if=/dev/block/by-name/boot of=/data/local/tmp/boot.img'
adb pull /data/local/tmp/boot.img
```

Nên giữ: boot, recovery, dtbo, vbmeta, super, efs, sec_efs, persist, modem/apnhlos, param, up_param.
**efs/sec_efs chứa IMEI**, mất là không khôi phục được. Trên Windows đừng dùng `adb exec-out ... > file`,
vì nó làm hỏng dữ liệu nhị phân. Hãy `dd` vào `/data/local/tmp` rồi `adb pull`.

## 2. Mã nguồn

```sh
git clone <repo này> && cd galaxy-a11-linux-server
# Kernel.tar.gz lấy từ zip "SM-A115F ... Opensource" (bản A115FXXU4CWC1) ở opensource.samsung.com
sh scripts/fetch-sources.sh ~/Downloads/Kernel.tar.gz
```

## 3. Firmware WiFi (từ máy của bạn)

```sh
sh scripts/extract-firmware.sh
```

## 4. Build

```sh
pmbootstrap init        # channel edge; chọn tạm device bất kỳ (vd. qemu-aarch64), UI console, openrc.
                        # build.sh sẽ chép recipe A11 vào pmaports rồi tự chuyển device sang samsung-a11
                        # giữ tên tài khoản mặc định "user" (script và cấu hình dùng tên này)
sh scripts/build.sh <mật-khẩu-cho-tài-khoản-user>
```

`build.sh` chép 4 recipe vào pmaports, tính lại checksum, build kernel (gcc6, ~30–60 phút), firmware,
device và tweaks, tạo ảnh rootfs rồi export vào `out/` (`boot.img`, `samsung-a11.img`).

Kiểm tra driver WiFi khớp ABI (khuyên làm):

```sh
APK=$(ls "$(pmbootstrap config work)"/packages/edge/aarch64/linux-samsung-a11-*.apk | tail -1)
rm -rf /tmp/k && mkdir -p /tmp/k && tar -xzf "$APK" -C /tmp/k 2>/dev/null
python3 tools/crccmp.py /tmp/k/usr/lib/modules-a11/wlan.ko /tmp/k/usr/share/kernel/samsung-a11/Module.symvers
# phải ra: 0 mismatched
```

## 5. Nạp

1. Tắt máy. Giữ **Vol+ và Vol−** rồi cắm cáp USB, sau đó bấm **Vol+** để vào Download mode.
2. `sh scripts/flash.sh out/boot.img out/samsung-a11.img`

Máy khởi động lại vào Linux. Lần đầu sẽ mở rộng rootfs cho đầy phân vùng userdata.
Không cần nạp vbmeta. Nếu bootloader từ chối boot.img thì dùng `tools/vbmeta-disable.py`.

## 6. Cấu hình lần đầu

Cắm cáp USB vào máy tính. Máy tính tự nhận IP 172.16.42.2, rồi:

```sh
scp scripts/setup-server.sh user@172.16.42.1:
ssh user@172.16.42.1
sudo sh setup-server.sh --user <tên> --copy-keys \
     --wifi "<SSID>" "<mật-khẩu-wifi>" --timezone Asia/Ho_Chi_Minh
```

Thêm `--allow-users "<tên> user"` nếu chỉ muốn các tài khoản này được SSH vào.
Sau đó rút cáp. Màn hình sẽ hiện IP WiFi: `ssh <tên>@<IP>`.

## 7. Cập nhật sau này

- Gói tweaks/firmware: build lại, chép `.apk` lên máy, `sudo apk add ./samsung-a11-tweaks-*.apk`.
- Kernel: `apk add` gói kernel mới, `/boot/boot.img` được tạo lại. Sao lưu BOOT rồi ghi từ chính Linux:
  `sudo dd if=/dev/disk/by-partlabel/boot of=/root/boot-backup.img`
  `sudo dd if=/boot/boot.img of=/dev/disk/by-partlabel/boot bs=1M conv=fsync`
  (trên SM-A115F `boot` trỏ tới mmcblk0p62; kiểm tra bằng `ls -l /dev/disk/by-partlabel/` trước).
