# 📋 Nhật Ký Thực Thi: Bổ sung tính năng tự cập nhật & cài đặt In-App OTA qua GitHub Releases cho Mi Wi-Fi Guard

- **Ngày thực hiện**: 2026-12-14 00:57:10
- **Agent phụ trách**: `qa-release-specialist`
- **Yêu cầu gốc**: Bổ sung tính năng update và cài đặt self-app thông qua GitHub Releases cho ứng dụng Native Flutter `mobile/` (`Mi Wi-Fi Guard`).
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Phân Tích & Kế Hoạch (Analysis & Planning)
- **Bối cảnh & Mục tiêu kỹ thuật**:
  - Giúp ứng dụng `mobile/` (`com.khuongnv.mi_wifi_guard`) tự kiểm tra bản phát hành mới nhất trên `https://api.github.com/repos/khuongnv/router-xiaomi-ax3000/releases/latest`, tải streaming APK có thanh tiến độ theo thời gian thực (hỗ trợ hủy tải và tái sử dụng tệp đã tải) và gọi thẳng trình cài đặt hệ thống Android qua `FileProvider` (không cần mở trình duyệt ngoài).
  - Đồng bộ cấu hình ký Android Release Keystore (`CN=Mi Router AX3000`) giữa bản build cục bộ và GitHub Actions (`.github/workflows/release.yml`) để việc tự cập nhật ghi đè (OTA Self-Update) không bao giờ gặp lỗi xung đột chữ ký.
- **Phạm vi ảnh hưởng**: `mobile/`, `.github/workflows/release.yml`, `docs/logs/`.

## 2. Chi Tiết Các Bước Thực Hiện (Execution Steps)
- **Bước 1 — Hạ tầng Android Native & Release Signing**:
  - Thêm `package_info_plus: ^8.1.1` và `url_launcher: ^6.3.1` vào `mobile/pubspec.yaml`.
  - Thêm quyền `REQUEST_INSTALL_PACKAGES` và `androidx.core.content.FileProvider` (`${applicationId}.fileprovider`) vào `mobile/android/app/src/main/AndroidManifest.xml` cùng `res/xml/file_paths.xml`.
  - Nâng cấp `MainActivity.kt` (vẫn kế thừa `FlutterFragmentActivity` cho Face ID / Vân tay) bổ sung `MethodChannel("com.khuongnv.mi_wifi_guard/updater")` với các hàm: `getUpdateDir`, `getSupportedAbis`, `canRequestPackageInstalls`, `openInstallPermissionSettings`, `installApk`.
  - Cấu hình `mobile/android/app/build.gradle.kts` đọc `mobile/android/key.properties` + `upload-keystore.jks` (đều nằm trong `.gitignore`), thêm mẫu `mobile/android/key.properties.example`.
- **Bước 2 — Dịch vụ & Giao diện Cập nhật OTA**:
  - Tạo `mobile/lib/data/update/update_service.dart` hỗ trợ so sánh SemVer, chọn thông minh tệp `MiWifiGuard-*.apk` khớp ABI (`arm64-v8a`, `armeabi-v7a`, `x86_64`) hoặc bản universal, tải streaming có tiến độ và hủy tải an toàn.
  - Tạo `mobile/lib/ui/widgets/update_sheet.dart` phong cách Liquid Glass hiển thị changelog từ GitHub, tiến độ tải MB/%, nút hủy, hướng dẫn cấp quyền cài đặt từ nguồn ngoài (tái sử dụng tệp đã tải sẵn) và mở link GitHub trên iOS.
- **Bước 3 — Tích hợp vào `DevicesScreen`**:
  - Tự động kiểm tra ngầm khi mở app; hiển thị Banner **Có bản cập nhật mới** + chấm cam trên menu `⋯` khi phát hiện phiên bản mới.
  - Thêm mục **Kiểm tra cập nhật** (kèm số phiên bản hiện tại) trong menu `⋯`.
- **Bước 4 — Nâng cấp GitHub Actions Release Pipeline**:
  - Cập nhật `.github/workflows/release.yml` để chạy test `backend/`, `web-app/` và `mobile/`, ký APK bằng cùng Release Keystore secrets, xác minh chữ ký không phải debug, và xuất bản `MiWifiGuard-vX.Y.Z.apk`, `MiWifiGuard-vX.Y.Z-arm64-v8a.apk`, và `MiWifiGuard-vX.Y.Z-ios-unsigned.ipa` lên GitHub Releases mỗi khi push tag `v*`.

## 3. Danh Sách Tệp Thay Đổi (Impacted Files)
- `[Modified]` `mobile/pubspec.yaml`
- `[Modified]` `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/android/app/src/main/kotlin/com/khuongnv/mi_wifi_guard/MainActivity.kt`, `mobile/android/app/build.gradle.kts`
- `[Created]` `mobile/android/app/src/main/res/xml/file_paths.xml`, `mobile/android/key.properties.example`
- `[Created]` `mobile/lib/data/update/update_service.dart`, `mobile/lib/ui/widgets/update_sheet.dart`
- `[Modified]` `mobile/lib/ui/screens/devices_screen.dart`, `mobile/test/widget_test.dart`, `.github/workflows/release.yml`

## 4. Kiểm Thử & Xác Minh (Verification & Testing)
- `flutter analyze --no-fatal-infos`: **0 lỗi, 0 cảnh báo** (`ANALYZE_EXIT=0`).
- `flutter test`: **6/6 test đạt 100%** (`TEST_EXIT=0`, bao gồm unit test `UpdateService.isNewer`, `sanitizeVersionFileName`, `formatBytes`, `selectBestApkAsset` chọn đúng ABI/universal).
- `flutter build apk --release --split-per-abi`: **Thành công** (`BUILD_EXIT=0`), xác minh chữ ký bằng `apksigner verify --print-certs`:
  - `CN=Mi Router AX3000, OU=Mobile, O=khuongnv, L=Hanoi, ST=Hanoi, C=VN`
  - `SHA-256: 964f7c16a4627d69d33602311b22ac53052b2788f18b6686bfbfeb9e6528d382`
  - APK đầu ra: `app-arm64-v8a-release.apk` (18.17 MB), `app-armeabi-v7a-release.apk` (15.99 MB), `app-x86_64-release.apk` (19.41 MB).

## 5. Kết Luận & Hướng Dẫn Tiếp Theo (Conclusion & Next Steps)
- Đã cập nhật bộ icon mới **AX3000 Wi-Fi Manager** (xử lý full-bleed bỏ viền trắng, tạo Android Legacy mipmap + Adaptive Icon bleed mượt mà + đầy đủ 15 kích thước iOS AppIcon + hiển thị trong `LoginScreen` & `BiometricLockScreen`) và build lại Signed Release APK (`app-arm64-v8a-release.apk` 20.0 MB, 6/6 test đạt).
- Cài bản Signed Release APK hiện tại (`v2.0.0+2`) lên điện thoại Android.
- Về sau mỗi khi tăng version trong `mobile/pubspec.yaml` (VD `2.0.1+3`) và đẩy Git Tag `v2.0.1`, GitHub Actions sẽ tự build & đăng APK cùng chữ ký lên GitHub Releases; app trên điện thoại sẽ tự báo cập nhật, tải trực tiếp và cài đặt đè trong 1 chạm.
