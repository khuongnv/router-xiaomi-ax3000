# 📦 PROCESS: Tải Streaming & Cài Đặt Cập Nhật APK Trực Tiếp Trong Ứng Dụng (Flutter)

- **Liên kết Plan**: `docs/plans/PLAN_20261212_05_FLUTTER_UI.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/update/update_service.dart`, `mobile-app/lib/ui/widgets/floating_glass_nav_bar.dart`, `mobile-app/lib/ui/screens/home_shell.dart`, `mobile-app/lib/ui/screens/system_screen.dart`, `mobile-app/test/widget_test.dart`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `mobile-app/lib/data/update/update_service.dart`:
  - Thêm `AppRelease.apkSizeBytes`, `DownloadProgress`, `DownloadCancelToken`, `DownloadCancelledException`, `sanitizeVersionFileName()`.
  - Cài đặt `downloadApk()` tải streaming trực tiếp ra file `.apk.part` (không nạp toàn bộ vào RAM), báo tiến độ `%` và `MB/MB`, hỗ trợ Huỷ, dọn APK cũ, tái sử dụng file đã tải đủ dung lượng, và gọi native `MethodChannel` kiểm tra quyền + cài đặt APK.
- `[Modified]` `mobile-app/lib/ui/widgets/floating_glass_nav_bar.dart` & `home_shell.dart`:
  - Tự động kiểm tra cập nhật âm thầm 1 lần khi mở app và hiển thị chấm đỏ nhỏ (badge) trên tab **Hệ thống** khi có phiên bản mới.
- `[Modified]` `mobile-app/lib/ui/screens/system_screen.dart`:
  - Tải và cài đặt 1 chạm trực tiếp ngay trong thẻ **Ứng dụng & Cập nhật** (thanh tiến độ `%`, nút Huỷ, hộp thoại hướng dẫn cấp quyền `REQUEST_INSTALL_PACKAGES` + nút `Cài đặt ngay` không tải lại; iOS fallback mở GitHub Release).
- `[Modified]` `mobile-app/test/widget_test.dart`:
  - Bổ sung unit test cho `sanitizeVersionFileName` (chống ký tự lạ / path traversal) và `DownloadProgress`.
