# 📋 PLAN: Cấu Hình Native Android Cho Tải & Cài Đặt APK Trực Tiếp Trong Ứng Dụng (OTA)

- **Mã kế hoạch**: `PLAN_20261212_05_BUILD_CONFIG`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/android/app/src/main/AndroidManifest.xml`, `mobile-app/android/app/src/main/res/xml/file_paths.xml`, `mobile-app/android/app/src/main/kotlin/com/khuongnv/mirouter/MainActivity.kt`
- **Kế thừa từ**: `D:\Project\github.com\ping` (`AndroidManifest.xml`, `file_paths.xml`, `GitHubUpdateManager.kt`)
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Vấn Đề Hiện Tại

Hiện tại trong `mobile-app/lib/ui/screens/system_screen.dart` (dòng 190–194), nút **Tải bản cài đặt APK** chỉ gọi `launchUrl(..., mode: LaunchMode.externalApplication)`, buộc người dùng phải nhảy sang trình duyệt ngoài, tự tải file và tự mở quản lý tệp để cài thủ công.

---

## 2. Giải Pháp Native Android (Không Thêm Plugin Thứ 3)

Để tránh rủi ro xung đột build với Gradle 9 / AGP 9.1 / Kotlin 2.4 và đảm bảo trải nghiệm mượt như dự án `Ping`, tích hợp trực tiếp **Android Native `FileProvider` + `MethodChannel`** ngay trong `MainActivity.kt` (không cần thêm package bên ngoài vào `pubspec.yaml`):

### 2.1. Quyền & `FileProvider` trong `mobile-app/android/app/src/main/AndroidManifest.xml` `[Modify]`
- Bổ sung quyền cài gói APK cho Android 8+ (API 26+):
  ```xml
  <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>
  ```
- Khai báo `androidx.core.content.FileProvider` bên trong `<application>` (giống hệt dự án `Ping`):
  ```xml
  <provider
      android:name="androidx.core.content.FileProvider"
      android:authorities="${applicationId}.fileprovider"
      android:exported="false"
      android:grantUriPermissions="true">
      <meta-data
          android:name="android.support.FILE_PROVIDER_PATHS"
          android:resource="@xml/file_paths" />
  </provider>
  ```

### 2.2. Khai báo đường dẫn chia sẻ tệp: `mobile-app/android/app/src/main/res/xml/file_paths.xml` `[Create]`
```xml
<?xml version="1.0" encoding="utf-8"?>
<paths xmlns:android="http://schemas.android.com/apk/res/android">
    <external-files-path name="update_downloads" path="Download/" />
    <cache-path name="update_cache" path="updates/" />
</paths>
```

### 2.3. Cầu nối Native `MethodChannel`: `mobile-app/android/app/src/main/kotlin/com/khuongnv/mirouter/MainActivity.kt` `[Modify]`
Đăng ký channel `com.khuongnv.mirouter/updater` trong `configureFlutterEngine(flutterEngine)` cung cấp 4 phương thức gọn, an toàn:
1. `getUpdateDir` → trả về đường dẫn `getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS)` (fallback sang `File(cacheDir, "updates")`), tự tạo thư mục nếu chưa có.
2. `canRequestPackageInstalls` → trên Android 8+ (`Build.VERSION.SDK_INT >= Build.VERSION_CODES.O`) trả về `packageManager.canRequestPackageInstalls()`, cũ hơn trả `true`.
3. `openInstallPermissionSettings` → mở thẳng màn hình cài đặt quyền `Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES` cho đúng `package:$packageName`.
4. `installApk(path: String)` → kiểm tra file tồn tại, lấy `content://` URI qua `FileProvider.getUriForFile(this, "$packageName.fileprovider", file)` và gọi `startActivity` với `Intent.ACTION_VIEW`, MIME `application/vnd.android.package-archive`, cờ `FLAG_ACTIVITY_NEW_TASK | FLAG_GRANT_READ_URI_PERMISSION`.

### 2.4. Lưu ý quan trọng về Chữ Ký Số APK (Signing Key)
- Android chỉ cho phép **cài đè cập nhật trực tiếp** (giữ nguyên dữ liệu đăng nhập Keystore/SharedPreferences) khi APK mới và APK đang cài trên máy được ký bằng **cùng một Keystore**.
- Khi build cục bộ bằng `/deploy-app android` trên cùng máy phát triển, các bản `v1.0.0`, `v1.1.0`, `v1.2.0`... đều dùng cùng keystore mặc định nên nâng cấp đè mượt mà.
- *(Gợi ý mở rộng về sau nếu muốn cài đè giữa bản build máy cá nhân và bản build GitHub Actions)*: tạo 1 `release.keystore` cố định và đưa vào GitHub Secrets.

---

## 3. Danh Sách Tệp Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/android/app/src/main/AndroidManifest.xml` | `[Modify]` | Thêm quyền `REQUEST_INSTALL_PACKAGES` và `FileProvider` |
| `mobile-app/android/app/src/main/res/xml/file_paths.xml` | `[Create]` | Khai báo thư mục `Download/` & `updates/` cho `FileProvider` |
| `mobile-app/android/app/src/main/kotlin/com/khuongnv/mirouter/MainActivity.kt` | `[Modify]` | Cài đặt `MethodChannel("com.khuongnv.mirouter/updater")` hỗ trợ tải/kiểm tra quyền/cài APK 1 chạm |
