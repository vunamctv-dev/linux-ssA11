# Ghi chú kỹ thuật: những cái bẫy đã gặp

## WiFi: module Samsung không bao giờ khớp ABI

- Nạp `pronto_wlan.ko` có sẵn của Samsung (kể cả `insmod -f`) làm kernel panic: *Unable to handle kernel paging request*.
- Mã nguồn kernel Samsung công bố **khác** bản họ build thật. `/proc/config.gz` của Android có các tuỳ chọn
  không tồn tại trong mã nguồn (SEC_MM, KSWAPD_CPU, SGL_ALLOC, CRYPTO_ACOMP2, USB_F_SS_MON_GADGET…).
  Vì vậy CRC symbol luôn lệch. Đã thử đưa config về giống bản gốc mà vẫn lệch 81/279.
- Cách giải: build **prima 3.0.11.85.9** (đúng phiên bản Samsung dùng) từ CodeLinaro, tag
  `LA.UM.9.6.2.c28-03900-89xx.0`, cùng lúc với kernel. Kết quả: 273 symbol, 0 lệch (`tools/crccmp.py`).
- Thư mục mã nguồn phải tên `qcom-opensource-prima`: Kbuild thấy chữ "opensource" thì bật `WLAN_OPEN_SOURCE`.
- Kernel chỉ khởi động lõi WCNSS khi userspace **mở** `/dev/wcnss_wlan` (trên Android việc này do
  wcnss-service làm). `a11-wifi-load` giữ fd mở, chờ 3 s, `insmod`, rồi ghi `sta` vào `fwpath`.
- `wlan.ko` để ở `/usr/lib/modules-a11/`, không để ở `/lib/modules/<kver>/`. Nếu thư mục đó tồn tại,
  mkinitfs đòi `modules.dep` và danh sách module mặc định mà kernel built-in này không có.

## Màn hình: không được dùng fbcon

- Panel txd13 ft8165 720x1560, video mode, MDSS fb0 32 bpp.
- Gắn fbcon (`FBIOPUT_CON2FBMAP`) làm **máy treo cứng**: fbcon giữ khoá console, còn MDSS chờ commit mãi.
- Vì vậy `a11-screen` vẽ chữ thẳng vào `/dev/fb0`: font 8x16 phóng x3, double buffer, unblank + pan một lần.
  Panel ở video mode nên chỉ cần ghi vào bộ nhớ là hiện.
- Nút nguồn nằm trên `qpnp_pon`. `a11-screen` chiếm thiết bị này (EVIOCGRAB), nên elogind được đặt bỏ qua nút nguồn.

## Khởi động chậm (~2 phút)

udev `v4l_id` mở node video của venus, nên kernel ngồi chờ firmware `venus.mdt` (không có) cho tới khi hết hạn.
Cách sửa: thêm một file rỗng `/etc/udev/rules.d/60-persistent-v4l.rules`. Màn hình giờ lên sau khoảng 10 s.

## Đồng hồ

- Máy không có RTC dùng được: `hwclock` đọc ra năm 1973/2019 và không ghi được.
- Đã thay bằng `swclock`, lưu giờ lúc tắt máy vào `/var/lib/misc/openrc-shutdowntime`. chrony (có sẵn trong postmarketOS) có
  sẵn `makestep 1 -1`, nên chỉnh lại giờ ngay khi có mạng.
- Bẫy: OpenRC bỏ qua service được tạo lúc đồng hồ đang sai. Cách chữa: `touch` file init rồi `rc-update -u`.
- Bẫy: chạy `swclock` khi máy đang hoạt động sẽ kéo lùi giờ. Cách chữa: `rc-service chronyd restart`.

## Tiết kiệm điện và USB

- Cmdline gốc có `lpm_levels.sleep_disabled=1`. Bình thường Android xoá cờ này sau khi boot.
  `a11-power` ghi 0, cộng với governor schedutil: dòng tiêu thụ lúc rảnh giảm từ khoảng 330 mA xuống khoảng 86 mA.
- Khi CPU nghỉ sâu, tốc độ USB host chỉ còn khoảng 5 MB/s (thay vì 24 MB/s), do độ trễ ngắt.
  `a11-usb-perf` (udev) tắt nghỉ sâu khi có thiết bị USB cắm vào.
- Không dùng suspend, vì suspend sẽ làm mất SSH.

## Mạng / bảo mật

- Kernel **không có nf_tables**: service `nftables` luôn lỗi. Dùng `iptables-legacy`; lệnh `iptables` thường
  trỏ tới backend nft nên không chạy.
- Không có `xt_recent`. Giới hạn SSH dùng `hashlimit`, 30 kết nối mới mỗi phút cho mỗi IP.
- ICMPv6 phải được ACCEPT **trước** luật DROP INVALID. Trên 4.9, gói ND bị xếp vào INVALID.
- Keyfile NetworkManager phải ghi `ipv4.link-local=4`. Chữ `fallback` bị bỏ qua mà không báo lỗi.
- `PerSourcePenalties` (OpenSSH ≥ 9.8) có thể chặn tạm chính IP của bạn. Cáp USB được miễn.

## zram

Service gốc `postmarketos-zram-swap` gọi `modprobe zram` dưới `set -e`. zram đã built-in và không có
`/lib/modules`, nên `modprobe` lỗi và script dừng ngay. `a11-zram` dùng `zramctl` trực tiếp, và khi dừng thì reset
thiết bị (`zramctl -r` sẽ hot-remove luôn node).

## Pin

Driver `smb5-lib.c` (Huaqin/Samsung) có `store_mode`: ≥ 70 % thì ngắt nguồn vào (USB suspend), < 60 % thì sạc lại,
và đặt FCC 500 mA. Driver reset giá trị này mỗi lần boot, nên `a11-battery` ghi lại.

## Phân vùng (SM-A115F)

BOOT = `mmcblk0p62` (64 MB), recovery p61, dtbo p27, vbmeta p17, userdata p78 (rootfs Linux, loop).
Từ chính Linux có thể ghi BOOT bằng `dd` mà không cần Download mode.

## Bootloader

- boot.img header v2, pagesize 2048, base 0x80000000. Dùng **DTB gốc ghép sẵn** (`samsung-a11-stock.dtb`, lấy từ
  boot.img A115FXXU4CWC1) để bootloader vẫn áp được overlay trong phân vùng dtbo gốc.
- `disable_skip_initramfs.patch`: cho kernel dùng ramdisk, vì Samsung bỏ qua nó khi `skip_initramfs`.
- `mdss-panel-to-fb-var.patch` (Ion Agorria, dùng phổ biến trong pmaports): khi unblank, cập nhật luôn
  `fb_info->mode` và modelist theo thông số panel, để chế độ màn hình fb0 không bị lệch.
