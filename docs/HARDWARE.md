# Phần cứng

Samsung Galaxy A11 SM-A115F/DS: Snapdragon 450 (msm8953, 8× Cortex-A53, tối đa 1.8 GHz), RAM 3 GB
(2.8 GB dùng được), eMMC 32 GB, màn hình 720x1560.

| Bộ phận | Trạng thái | Ghi chú |
|---|---|---|
| CPU 8 nhân, cpufreq | ✅ | schedutil, rảnh 652 MHz |
| RAM, zram | ✅ | zram 1.5 GB zstd |
| eMMC | ✅ | rootfs trong userdata (~23 GB) |
| Màn hình (fb0) | ✅ | chỉ vẽ chữ trực tiếp, **không fbcon** |
| Đèn nền | ✅ | `/sys/class/leds/lcd-backlight` |
| Nút nguồn / Vol− (qpnp_pon), Vol+ (gpio_keys) | ✅ | nút nguồn do a11-screen xử lý |
| Rung | ✅ | `/sys/class/leds/vibrator` |
| Cảm ứng (fts_ts) | ⚪ | driver lên, không dùng |
| WiFi 2.4 GHz (WCNSS/pronto) | ✅ | prima 3.0.11.85.9 tự build |
| USB gadget (RNDIS) | ✅ | 172.16.42.1 ↔ PC 172.16.42.2 |
| USB OTG host | ✅ | USB stick, ổ cứng, USB-LAN, bàn phím; ~22 MB/s |
| Pin, sạc | ✅ | dung lượng/nhiệt độ/dòng; giới hạn 60–70 % |
| Cảm biến nhiệt | ✅ | thermal zones "apc*" |
| microSD | ⚪ | khe có. Automount hỗ trợ (chỉ nhận thẻ loại SD, không bao giờ eMMC), chưa thử |
| Bluetooth | ❌ | chưa cấu hình |
| Âm thanh | ❌ | không có sound card |
| Modem 4G, GPS | ❌ | modem để offline |
| Camera, GPU, video (venus) | ❌ | không cần cho server |
| RTC | ❌ | không ghi được → swclock + NTP |
