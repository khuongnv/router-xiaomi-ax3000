# 📋 Nhật Ký Thực Thi: Nâng cấp App Flutter native (Face ID/Vân tay, DB-First, Quản lý/Hàng chờ, Hẹn giờ 2g, QR Wi-Fi)

- **Ngày thực hiện**: 2026-12-14 00:45:25
- **Agent phụ trách**: `flutter-ui-specialist`
- **Yêu cầu gốc**: Xây dựng App Mobile 100% Native tận dụng Face ID / Vân tay (`local_auth`), đồng bộ toàn bộ tính năng DB-First, Quản lý / Hàng chờ, Hẹn giờ Whitelist, Ghép nối + QR và Wi-Fi QR với Backend Mac M1 Pro qua Tailscale Funnel HTTPS.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Phân Tích & Kế Hoạch (Analysis & Planning)
- **Bối cảnh & Mục tiêu kỹ thuật**:
  - Chuyển `mobile/` (`mi_wifi_guard` v2.0.0+2) thành ứng dụng Native 100% hỗ trợ khóa ứng dụng bằng **Face ID (iOS)** và **Vân tay (Android)** theo chuẩn ứng dụng ngân hàng (tự khóa khi mở app và tự khóa lại khi rời app sang nền ≥ 15 giây).
  - Kết nối mặc định tới HTTPS công khai (`https://khuongnv-m1pro.tail658f00.ts.net`), không yêu cầu bật Tailscale VPN trên điện thoại khi dùng 4G/5G.
  - Đồng bộ 100% kiến trúc DB-First + phát hiện sai lệch Router (drift) + 2 tab tinh gọn (`Thiết bị` & `Wi-Fi`), gộp icon trạng thái trên thẻ thiết bị để tên thiết bị dài hiển thị đủ 2 dòng không bị cắt `...`.
- **Phạm vi ảnh hưởng**: `mobile/` (Flutter Android & iOS) và `docs/logs/`. Không đụng vào `web-app/` hay `mobile-app/` legacy.
- **Phân chia nhiệm vụ các Agent**:
  - `lead-architect`: Chuẩn hóa hợp đồng API DB-First và cấu trúc 2 tab.
  - `flutter-ui-specialist`: Thiết kế Liquid Glass AMOLED, `BiometricLockScreen`, `DevicesScreen`, `WifiScreen`, `PairingQrSheet`, `DeviceHistorySheet`, `access_sheets.dart`.
  - `qa-release-specialist`: Chạy `flutter analyze`, `flutter test`, build Android release APK (`--split-per-abi`).

## 2. Chi Tiết Các Bước Thực Hiện (Execution Steps)
- **Bước 1 — Cấu hình Native Biometric & Dependencies**:
  - Cập nhật `mobile/pubspec.yaml` lên `2.0.0+2`, thêm `local_auth: ^2.3.0` và `qr_flutter: ^4.1.0`.
  - Android: thêm quyền `USE_BIOMETRIC`, `USE_FINGERPRINT` vào `AndroidManifest.xml`; chuyển `MainActivity.kt` sang kế thừa `FlutterFragmentActivity`.
  - iOS: thêm `NSFaceIDUsageDescription` vào `Info.plist`.
- **Bước 2 — Tầng dữ liệu DB-First & Security**:
  - Tạo `BiometricService` (`mobile/lib/data/security/biometric_service.dart`).
  - Nâng cấp `SessionStore` (URL mặc định `https://khuongnv-m1pro.tail658f00.ts.net`, lưu cờ bật/tắt khóa sinh trắc học), `device_models.dart`, `formatters.dart` (`formatCountdown`, `buildWifiQrPayload`, `operationActionLabel`) và `backend_api.dart`.
- **Bước 3 — Màn hình khóa, Ghép nối QR & Bottom Sheets**:
  - Tạo `BiometricLockScreen` (tự gọi Face ID/Vân tay khi hiển thị, hỗ trợ đăng xuất dự phòng).
  - Tạo `PairingQrSheet` (mã QR Wi-Fi offline `QrImageView`, đếm ngược 1 giây, quét tuần tự 5s, duyệt nhanh 2g / Quản lý, Khóa Whitelist ngay).
  - Nâng cấp `DeviceHistorySheet` thành Bottom Sheet chi tiết đầy đủ nút thao tác + lịch sử Thao tác / Online-Offline.
  - Tạo `access_sheets.dart` (`showTimedAccessSheet`, `showApproveDeviceSheet`, `showManualMacSheet`).
- **Bước 4 — Hoàn thiện Giao diện chính & Lifecycle Lock**:
  - Viết mới `WifiScreen` (QR Wi-Fi offline + phóng to fullscreen + copy mật khẩu + sửa SSID/mật khẩu + Cài đặt nâng cao gập gọn).
  - Viết lại `DevicesScreen` (DB-First + đối soát ngầm, banner sai lệch 2 chiều, 3 tab `Quản lý`/`Hàng chờ`/`Nhật ký`, gộp icon trạng thái trái cho tên thiết bị dài, đếm ngược hẹn giờ từng giây, menu `⋯` kèm công tắc bật/tắt Face ID/Vân tay).
  - Cập nhật `HomeShell` (chỉ 2 tab `Thiết bị` & `Wi-Fi`), `LoginScreen` và `main.dart` (`WidgetsBindingObserver` tự khóa sau ≥ 15s ở nền).
  - Xóa 2 tệp v1 cũ (`settings_screen.dart`, `add_device_sheet.dart`) và cập nhật unit/widget test.

## 3. Danh Sách Tệp Thay Đổi (Impacted Files)
- `[Modified]` `mobile/pubspec.yaml`, `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/main/kotlin/com/khuongnv/mi_wifi_guard/MainActivity.kt`, `mobile/ios/Runner/Info.plist`
- `[Modified]` `mobile/lib/core/utils/formatters.dart`, `mobile/lib/data/models/device_models.dart`, `mobile/lib/data/storage/session_store.dart`, `mobile/lib/data/api/backend_api.dart`
- `[Created]` `mobile/lib/data/security/biometric_service.dart`, `mobile/lib/ui/screens/biometric_lock_screen.dart`, `mobile/lib/ui/screens/wifi_screen.dart`, `mobile/lib/ui/widgets/pairing_qr_sheet.dart`, `mobile/lib/ui/widgets/access_sheets.dart`
- `[Modified]` `mobile/lib/ui/widgets/device_history_sheet.dart`, `mobile/lib/ui/screens/devices_screen.dart`, `mobile/lib/ui/screens/home_shell.dart`, `mobile/lib/ui/screens/login_screen.dart`, `mobile/lib/main.dart`, `mobile/test/widget_test.dart`
- `[Deleted]` `mobile/lib/ui/screens/settings_screen.dart`, `mobile/lib/ui/widgets/add_device_sheet.dart`

## 4. Kiểm Thử & Xác Minh (Verification & Testing)
- `flutter analyze` trong `mobile/`: **0 lỗi, 0 cảnh báo** (chỉ còn 15 `info` deprecation từ kênh Flutter 3.47 đối với `package:flutter/material.dart`).
- `flutter test` trong `mobile/`: **5/5 test đạt 100%** (`formatDuration`/`formatCountdown`, `buildWifiQrPayload`, `BackendApi.normalizeServerUrl`, `DevicesSnapshot` DB-first + drift, `LoginScreen`).
- `flutter build apk --release --split-per-abi` trong `mobile/`: **Thành công** (`BUILD_EXIT=0`):
  - `mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (18.02 MB)
  - `mobile/build/app/outputs/flutter-apk/app-armeabi-v7a-release.apk` (15.88 MB)
  - `mobile/build/app/outputs/flutter-apk/app-x86_64-release.apk` (19.27 MB)

## 5. Kết Luận & Hướng Dẫn Tiếp Theo (Conclusion & Next Steps)
- Bản Android Release APK v2.0.0 đã sẵn sàng cài trực tiếp lên điện thoại Android (chọn `app-arm64-v8a-release.apk` cho máy đời mới).
- Nếu người dùng sử dụng iPhone, có thể đẩy mã nguồn `mobile/` sang máy Mac M1 Pro để build/cài iOS (kèm Face ID native) bằng Xcode/Flutter trên macOS.
