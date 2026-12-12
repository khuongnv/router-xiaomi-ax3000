# 📦 PROCESS: Cấu Hình Native Android FileProvider & MethodChannel Cho In-App OTA

- **Liên kết Plan**: `docs/plans/PLAN_20261212_05_BUILD_CONFIG.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/android/app/src/main/AndroidManifest.xml`, `mobile-app/android/app/src/main/res/xml/file_paths.xml`, `mobile-app/android/app/src/main/kotlin/com/khuongnv/mirouter/MainActivity.kt`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `mobile-app/android/app/src/main/AndroidManifest.xml`: Thêm quyền `REQUEST_INSTALL_PACKAGES` và đăng ký `androidx.core.content.FileProvider` (`${applicationId}.fileprovider`).
- `[Created]` `mobile-app/android/app/src/main/res/xml/file_paths.xml`: Khai báo vùng chia sẻ `Download/` (`external-files-path`) và `updates/` (`cache-path`).
- `[Modified]` `mobile-app/android/app/src/main/kotlin/com/khuongnv/mirouter/MainActivity.kt`: Cài đặt `MethodChannel("com.khuongnv.mirouter/updater")` hỗ trợ `getUpdateDir`, `canRequestPackageInstalls`, `openInstallPermissionSettings`, `installApk` qua `FileProvider` + `Intent.ACTION_VIEW` (không thêm plugin thứ 3).
