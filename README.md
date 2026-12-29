# Galaxy A11 → Linux server (postmarketOS / Nura)

Biến điện thoại **Samsung Galaxy A11 (SM-A115F, Snapdragon 450)** thành một **server Linux chạy dòng lệnh**,
thay hẳn Android. Máy được quản lý qua SSH (WiFi, dây mạng hoặc cáp USB). Màn hình hiện bảng trạng thái.

> *English:* Port of postmarketOS (Nura) to the Samsung Galaxy A11 SM-A115F (msm8953/SDM450), using the
> Samsung 4.9 vendor kernel. The phone becomes a headless console server: WiFi (self-built prima driver),
> SSH, status panel on the display, power key handling, power saving, firewall, zram, battery
> charge limit and USB OTG automount. Build: `scripts/build.sh`, flash: `scripts/flash.sh`, details in `docs/`.

## Chạy được những gì

| Phần cứng / tính năng | Trạng thái |
|---|---|
| Kernel Samsung 4.9.227 (A115FXXU4CWC1), khởi động thẳng vào Linux | ✅ |
| WiFi 2.4 GHz (driver prima 3.0.11.85.9 tự build, khớp ABI kernel) | ✅ tự kết nối lúc boot |
| SSH qua WiFi / mạng LAN / dây USB-LAN / cáp USB (RNDIS 172.16.42.1) | ✅ |
| Màn hình: bảng trạng thái (giờ, CPU %, nhiệt độ, RAM, pin, IP, WiFi) | ✅ |
| Nút nguồn: bấm = tắt/bật màn hình, giữ 3 s = tắt máy | ✅ |
| Tiết kiệm điện (schedutil + CPU nghỉ sâu), ~86 mA khi rảnh | ✅ |
| Tường lửa (iptables-legacy), SSH chỉ từ mạng nội bộ | ✅ |
| zram 1.5 GB, bảo vệ pin (giữ 60–70 %) | ✅ |
| USB OTG: tự gắn USB/ổ cứng (exFAT, FAT32, NTFS, ext4, f2fs) | ✅ ~22 MB/s |
| Khởi động ~10 s tới màn hình, ~45 s có SSH qua WiFi | ✅ |
| Âm thanh, camera, modem 4G, Bluetooth, GPU | ❌ không dùng (server) |

Chi tiết: [docs/HARDWARE.md](docs/HARDWARE.md).

## Cài đặt (tóm tắt)

> ⚠️ Xoá Android hoàn toàn. Cần bootloader đã mở khoá và **sao lưu toàn bộ phân vùng** trước.

1. Máy build Linux có `pmbootstrap`, `heimdall`, `adb`.
2. Lấy mã nguồn kernel Samsung + driver WiFi: `sh scripts/fetch-sources.sh Kernel.tar.gz`
3. Lấy firmware WiFi từ **chính máy của bạn** (Android gốc đã root): `sh scripts/extract-firmware.sh`
4. Build: `sh scripts/build.sh <mật-khẩu-cho-user>`
5. Vào Download mode, nạp: `sh scripts/flash.sh out/boot.img out/samsung-a11.img`
6. Cắm cáp USB vào máy tính, chép script lên rồi cấu hình:
   `scp scripts/setup-server.sh user@172.16.42.1:` → `ssh user@172.16.42.1` →
   `sudo sh setup-server.sh --user <tên> --copy-keys --wifi "<SSID>" "<mật-khẩu>"`

Hướng dẫn đầy đủ: [docs/INSTALL.md](docs/INSTALL.md) · Sử dụng hằng ngày: [docs/USAGE.md](docs/USAGE.md) ·
Ghi chú kỹ thuật (những cái bẫy đã gặp): [docs/TECHNICAL-NOTES.md](docs/TECHNICAL-NOTES.md) ·
Quay lại Android: [docs/RESTORE-ANDROID.md](docs/RESTORE-ANDROID.md)

## Cấu trúc

```
pmaports/device/testing/
  device-samsung-a11/     deviceinfo (boot.img header v2, offsets, cmdline gốc)
  linux-samsung-a11/      kernel Samsung + config + 2 patch + DTB gốc + build prima wlan.ko
  firmware-samsung-a11/   firmware WCNSS (KHÔNG có trong repo, tự trích) + a11-wifi-load
  samsung-a11-tweaks/     mọi thứ biến máy thành server (màn hình, nút nguồn, WiFi, tiết kiệm
                          điện, tường lửa, zram, pin, USB automount, SSH, mạng cáp USB)
scripts/   fetch-sources.sh · extract-firmware.sh · build.sh · flash.sh · setup-server.sh
tools/     crccmp.py (kiểm tra ABI module) · vbmeta-disable.py
docs/      hướng dẫn
```

## Không có trong repo

- **Firmware WiFi** (wcnss.*, WCNSS_*): độc quyền của Qualcomm/Samsung, không được phân phối lại.
  `scripts/extract-firmware.sh` chép từ máy của bạn.
- **Mã nguồn kernel Samsung** (~180 MB, GPL): tải ở opensource.samsung.com.
- **prima**: script tự tải từ CodeLinaro (tag `LA.UM.9.6.2.c28-03900-89xx.0`).

## Giấy phép

- Script, tài liệu, cấu hình và recipe: **MIT** (xem [LICENSE](LICENSE)).
- **GPL-2.0-only** (xem [LICENSE.GPL-2.0](LICENSE.GPL-2.0)): các patch kernel trong `linux-samsung-a11/`,
  `samsung-a11-tweaks/a11-screen.c` và `font8x16.h` (font lấy từ kernel Linux). Kernel Samsung và prima giữ GPL-2.0 gốc.
- Firmware thuộc chủ sở hữu (Qualcomm/Samsung) và không nằm trong repo.
