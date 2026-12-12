# 📋 Bảng Kiểm Tra Trước Khi Phát Hành Phiên Bản (Release Checklist)

Tài liệu kiểm tra dành cho `qa-release-specialist` và `lead-architect` trước khi xuất bản phiên bản mới của **Mi Router AX3000**.

---

## 🔍 Checklist Kiểm Tra

### 1. Kiểm tra mã nguồn & Bảo mật
- [ ] `git status` sạch, không có file nhạy cảm (`web-app/.env`, `docs/.telegram`) bị theo dõi.
- [ ] Không còn mật khẩu router hardcode trong bất kỳ file mã nguồn nào.
- [ ] Cam kết **Zero Ads 100%**.

### 2. Kiểm tra Web App & Flutter App
- [ ] Web App: `python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py` không có lỗi.
- [ ] Mobile App: `flutter analyze` sạch (0 issues) và `flutter test` pass 100%.
- [ ] Android: `AndroidManifest.xml` giữ `usesCleartextTraffic="true"` cho mạng LAN router.
- [ ] iOS: `Info.plist` giữ `NSAllowsLocalNetworking` và `NSLocalNetworkUsageDescription`.

### 3. Kiểm tra Tính Năng & Giao Diện Liquid Glass
- [ ] Đăng nhập: hoạt động với SHA1/SHA256, lưu mật khẩu an toàn bằng `FlutterSecureStorage`.
- [ ] Tổng quan: tốc độ Download/Upload, CPU/RAM/Uptime, top thiết bị, không polling ngầm khi chuyển tab.
- [ ] Thiết bị: lọc Tất cả / Online / Đang chặn, tìm kiếm, chặn / bỏ chặn / đổi tên có xác nhận.
- [ ] WiFi: đọc/lưu cấu hình 2.4GHz & 5GHz, bật/tắt WiFi có xác nhận.
- [ ] Hệ thống: hiển thị Model/Firmware/WAN/LAN/DHCP, đổi tên router, khởi động lại, nút kiểm tra bản cập nhật trỏ đúng `https://api.github.com/repos/khuongnv/router-xiaomi-ax3000/releases/latest`.

### 4. Triển khai Release
- [ ] Khởi tạo file log trong `docs/logs/`.
- [ ] Chạy `.agents/skills/deploy-app/scripts/deploy.ps1`.
- [ ] Giám sát GitHub Actions xuất bản `MiRouter-vX.Y.Z.apk` và `MiRouter-vX.Y.Z-ios-unsigned.ipa`.
