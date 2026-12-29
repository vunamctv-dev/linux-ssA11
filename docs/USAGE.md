# Sử dụng hằng ngày

## Đăng nhập

| Đường | Lệnh |
|---|---|
| Cùng WiFi/LAN | `ssh <user>@<IP trên màn hình>` |
| Cáp USB nối máy tính (RNDIS) | `ssh <user>@172.16.42.1` (luôn mở, kể cả khi tường lửa chặn chỗ khác) |
| Adapter USB-LAN | NetworkManager tự lấy DHCP. Nối thẳng không có DHCP thì dùng IP tự cấp 169.254.x.x |

Root không đăng nhập SSH được. Dùng `sudo`.

## Màn hình và nút nguồn

- Bấm nút nguồn: tắt hoặc bật màn hình. Màn hình tự tắt sau 2 phút.
- Giữ nút nguồn 3 giây: máy rung, hiện "Dang tat may...", rồi tắt.
- Tên đăng nhập hiện trên màn hình: `LOGIN_USER=` trong `/etc/conf.d/a11-screen`.

## WiFi

```sh
sudo nmcli device wifi connect "<SSID>" password "<mật-khẩu>"   # thêm mạng
nmcli connection show                                           # các mạng đã lưu
```

## Ổ USB (OTG)

Cắm vào là ổ được gắn ở `/media/<NHÃN>` và thuộc tài khoản trong `MOUNT_USER=` (`/etc/conf.d/a11-automount`).
Trước khi rút: `sudo usb-eject`. Log: `/var/log/a11-automount.log`.
Ổ cứng HDD 2.5" có thể cần hub USB có nguồn riêng, vì cổng OTG chỉ cấp khoảng 500 mA.

## Tường lửa

Luật nằm ở `/etc/a11-firewall/rules-v4` và `rules-v6`. Mặc định chặn mọi kết nối vào. Chỉ mở SSH từ
mạng nội bộ (192.168/16, 10/8, 172.16/12, 169.254/16, fe80::/10, fc00::/7), ping, DHCP, ICMPv6.
Cáp USB được tin cậy. Mở thêm cổng, ví dụ web 80:

```sh
sudo nano /etc/a11-firewall/rules-v4      # thêm trước COMMIT:  -A INPUT -p tcp --dport 80 -j ACCEPT
sudo setsid nohup a11-fw-trial </dev/null >/dev/null 2>&1 &
# mở một phiên SSH MỚI để thử. Còn vào được thì:
sudo touch /run/fw-ok                      # không xác nhận trong 120 s thì tường lửa tự mở lại hết
```

Kernel không có nftables, vì vậy phải dùng `iptables-legacy`. Lệnh `iptables` thường không chạy.

## Pin

Mặc định giữ pin ở 60–70 % khi cắm sạc liên tục (store_mode của Samsung, dòng sạc ≤ 500 mA).
Khi đã quá 70 % mà vẫn cắm sạc, máy báo "Discharging". Đó là bình thường.
Muốn sạc đầy: `BATTERY_PROTECT=no` trong `/etc/conf.d/a11-battery`, rồi `sudo rc-service a11-battery restart`.

## Hiệu năng / điện năng

- `a11-power`: governor schedutil và cho CPU nghỉ sâu (lpm). Lúc rảnh CPU chạy 652 MHz.
- Khi có thiết bị USB cắm vào, `a11-usb-perf` tạm tắt chế độ nghỉ sâu. Nếu không, tốc độ USB chỉ còn
  khoảng 5 MB/s, thay vì khoảng 24 MB/s.
- zram 1.5 GB zstd (`/etc/conf.d/a11-zram`).

## Log

- Quá trình khởi động: `/var/log/rc.log`.
- Kernel: `sudo dmesg`.
- WiFi: `sudo dmesg | grep -i -E "wcnss|wlan"`.
