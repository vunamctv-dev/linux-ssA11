# Quay lại Android

Cần bản sao lưu phân vùng đã làm ở bước 1 của INSTALL.md (boot, super, vbmeta, dtbo, recovery…).

1. Vào Download mode: tắt máy, giữ **Vol+ và Vol−**, cắm cáp, bấm **Vol+**.
2. Nạp lại các phân vùng gốc, ví dụ:
   ```sh
   heimdall flash --BOOT boot.img --RECOVERY recovery.img --DTBO dtbo.img --VBMETA vbmeta.img --SUPER super.img
   ```
   (Tên phân vùng lấy theo PIT: `heimdall print-pit`.)
3. Vào recovery (Vol+ + Power) → **Wipe data/factory reset**. Bước này xoá rootfs Linux trong userdata.

Cách khác: nạp firmware chính hãng A115FXXU4CWC1 (AP/BL/CP/CSC) bằng Odin hoặc heimdall.
**efs / sec_efs** (IMEI) không bị Linux đụng tới, nhưng vẫn nên giữ bản sao lưu.
