# AK3918EV300 / AK3919 + GC2033 + RTL8188ETV 2.4GHz OpenIPC FPV Camera

Chuyển đổi camera drone 5GHz (`LW-1281`, chip **Anyka AK3919 / AK3918EV300**, cảm biến **GalaxyCore GC2033** 1-lane MIPI) sang **Wi-Fi 2.4GHz (`RTL8188ETV`)** chạy **OpenIPC Linux 4.4.302 + Majestic Lite (H.264 phần cứng 720p/1080p 30 FPS)**, tự phát Wi-Fi AP độc lập và hỗ trợ ghép **bộ lặp tầm xa DJI Phantom 3 (`AR9342`)**.

> 📺 **Kênh YouTube hướng dẫn & chia sẻ dự án RC / FPV:** [MiniCraftLabRC](https://www.youtube.com/@MiniCraftLabRC)

---

## Tính năng đã hoàn thiện
- **H.264 phần cứng (`AKV Encoder Lib V2.2.21` / `Majestic Lite`):** 720p @ 30 FPS hoặc 1080p @ 20–25 FPS, độ trễ cực thấp (~50–80ms), hỗ trợ RTSP, WebRTC, MJPEG và OpenIPC Web UI.
- **Tự phát Wi-Fi 2.4GHz độc lập (AP Mode):** `rtl8188eus` (`8188eu.ko`) + `rtw-hostapd` + `udhcpd`. Cắm pin ~8 giây tự phát sóng không cần router nhà hay dây UART.
- **Màu chuẩn tự nhiên:** Đã sửa đúng bảng Gain `GC2033` (`0xb6/0x21/0xb1/0xb2`), `GPIO 14` reset, 1-lane MIPI `768 Mbps`, `MCLK 24 MHz`, và pha màu Bayer (`0x17 = 0x57`).
- **Tương thích bộ lặp tầm xa DJI Phantom 3 (`AR9342`):** Tự động nối kênh 6 (`FPV_CAM_2.4G_EXT`), mở trực tiếp trên iOS Safari (WebRTC), VLC, hoặc PC.

---

## Thông tin kết nối mặc định
- **Wi-Fi Camera (AP):** `FPV_CAM_2.4G` | Mật khẩu: `12345678`
- **Wi-Fi qua bộ lặp DJI `AR9342`:** `FPV_CAM_2.4G_EXT` | Mật khẩu: `12341234`
- **Web UI OpenIPC (WebRTC / Cài đặt):** `http://192.168.42.1/` (`root` / `12345678`)
- **Luồng RTSP H.264 (VLC / App FPV / iOS):** `rtsp://192.168.42.1/stream=0`
- **Shell không dây (bảo trì / nạp nóng):** `192.168.42.1:2323`

---

## Cấu trúc thư mục
- `firmware/uImage_gc2033` — Nhân Linux 4.4.302 tùy chỉnh cho `AK3918EV300/AK3919` + `GC2033` (`mtd1`, nạp tại `0x031000`).
- `firmware/rootfs_ap_majestic.sqsh` — OpenIPC rootfs tích hợp `8188eu.ko`, `hostapd`, `udhcpd`, và `Majestic Lite` (`mtd3`, nạp tại `0x233000`).
- `config/gc2033.conf` — File ISP tuning `V4.003` + bảng khởi tạo `GC2033` đã sửa màu (`0x17=0x57`), lưu tại `/mnt/root/etc/sensor/gc2033.conf` (`mtd4` JFFS2).
- `config/majestic.yaml` — Cấu hình `Majestic` 720p30 H.264 + RTSP + WebRTC.
- `src/sensor_gc2033.c` — Mã nguồn driver cảm biến `GC2033` cho nhân OpenIPC Linux 4.4.302.
- `src/fpv_mjpg_fast.c` — Streamer MJPEG dự phòng dùng `libjpeg` thuần số nguyên (`JDCT_IFAST`).
- `scripts/` — Bộ công cụ PowerShell nạp nóng qua Wi-Fi (`flash_uimage_wifi.ps1`, `flash_ap_majestic.ps1`) và cấu hình bộ lặp DJI `AR9342` (`DJI_Repeater_Web.bat`, `fix_dji_repeater.ps1`).

---

## Phân vùng Flash SPI NOR 8MB (`W25Q64`) & U-Boot Env
```text
mtdparts=spi0.0:196k(boot),2048k(kernel),8k(env),5632k(rootfs),-(rootfs_data)
kernel_size=1B0000
bootdelay=2
boot_normal=run read_kernel; bootm 82008000
bootargs=console=ttySAK0,115200n8 root=/dev/mtdblock3 rootfstype=squashfs init=/init mem=64M mtdparts=spi0.0:196k(boot),2048k(kernel),8k(env),5632k(rootfs),-(rootfs_data)
```

## Xem trên iOS / Android / PC
- **iOS Safari:** Nối Wi-Fi `FPV_CAM_2.4G` (hoặc `FPV_CAM_2.4G_EXT`) → mở `http://192.168.42.1/` → đăng nhập `root` / `12345678` → phóng to toàn màn hình.
- **VLC / RTSP Player:** Mở luồng `rtsp://192.168.42.1/stream=0` (chỉnh Network Caching = `100ms` để giảm độ trễ).
