# PLAN 20261212-08 — BUILD CONFIG: Khắc phục lỗi xung đột chữ ký APK khi cài đặt cập nhật In-App OTA

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `mobile-app/android/`, `.github/workflows/release.yml`, `.gitignore`, `.agents/skills/deploy-app/`
- **Phụ trách**: `qa-release-specialist`, `lead-architect`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Chẩn đoán nguyên nhân gốc (Root Cause Analysis)

Từ ảnh chụp màn hình lỗi cài đặt Android:
> ❌ *"Chưa cài đặt được ứng dụng do gói xung đột với một gói hiện có. Đã xảy ra lỗi với chữ ký nhà phát triển của APK."*

Kiểm tra `mobile-app/android/app/build.gradle.kts` (dòng 36) và `.github/workflows/release.yml` cho thấy **2 nguyên nhân kết hợp gây xung đột chữ ký**:

1. **`buildTypes.release` đang ký tạm bằng `signingConfigs.getByName("debug")`**:
   - Bản build trên máy Windows cục bộ ký bằng khóa debug riêng của máy (`%USERPROFILE%\.android\debug.keystore`).
   - Khi đẩy tag `v*`, **GitHub Actions (`.github/workflows/release.yml`)** chạy trên một runner `ubuntu-latest` mới tinh, tự sinh một `debug.keystore` **ngẫu nhiên khác hoàn toàn cho mỗi lần chạy CI**.
2. **GitHub Actions ghi đè artifact APK trên GitHub Releases**:
   - Job `release` dùng `softprops/action-gh-release@v2` tải đè `MiRouter-vX.Y.Z.apk` (ký bằng debug key ngẫu nhiên của runner CI) lên bản phát hành.
   - Do đó, `v1.2.0` đang cài trên điện thoại và `v1.2.1` tải về qua OTA có **cùng `applicationId = "com.khuongnv.mirouter"` nhưng khác chữ ký SHA-256**, nên Android chặn cài đè để bảo vệ ứng dụng.

---

## 2. Giải pháp triệt để (Production Release Signing)

Chuẩn hoá toàn bộ quy trình build Android (cả máy cục bộ và GitHub Actions) dùng **chung 1 Release Keystore cố định, duy nhất** cho `com.khuongnv.mirouter`:

### 2.1. Bảo vệ khóa bí mật trong `.gitignore` & tạo mẫu cấu hình
- Cập nhật `.gitignore` bổ sung:
  - `mobile-app/android/key.properties`
  - `*.jks`
  - `*.keystore`
- Tạo tệp mẫu `mobile-app/android/key.properties.example` (không chứa mật khẩu thật) để tài liệu hoá cấu trúc:
  ```properties
  storePassword=<mat-khau-keystore>
  keyPassword=<mat-khau-key>
  keyAlias=mirouter
  storeFile=upload-keystore.jks
  ```

### 2.2. Khởi tạo Release Keystore cố định (cục bộ, không commit Git)
- Dùng `keytool` (JDK 17 sẵn có trên máy) tạo 1 cặp khóa duy nhất:
  - Tệp: `mobile-app/android/app/upload-keystore.jks`
  - Thuật toán: `RSA 2048-bit`, thời hạn `10000` ngày (~27 năm)
  - Alias: `mirouter`
  - Mật khẩu mạnh sinh ngẫu nhiên, lưu cục bộ tại `mobile-app/android/key.properties` (đã gitignore).

### 2.3. Cấu hình `signingConfigs.release` trong `mobile-app/android/app/build.gradle.kts`
- Đọc `mobile-app/android/key.properties` nếu tồn tại:
  ```kotlin
  val keystoreProperties = Properties()
  val keystorePropertiesFile = rootProject.file("key.properties")
  val hasReleaseSigning = keystorePropertiesFile.exists()
  if (hasReleaseSigning) {
      keystorePropertiesFile.inputStream().use { keystoreProperties.load(it) }
  }
  ```
- Khai báo `signingConfigs { create("release") { ... } }` trỏ tới `storeFile`, `storePassword`, `keyAlias`, `keyPassword`.
- Trong `buildTypes.release`:
  - Sử dụng `signingConfigs.getByName("release")` khi có `key.properties`.
  - Chỉ fallback sang `debug` nếu build dev cục bộ chưa cấu hình keystore (in cảnh báo rõ ràng ra console Gradle).

### 2.4. Đồng bộ Keystore lên GitHub Actions Secrets & cập nhật `.github/workflows/release.yml`
- Đẩy 4 secrets lên repo GitHub `khuongnv/router-xiaomi-ax3000` bằng `gh secret set` (an toàn, mã hoá bởi GitHub):
  - `ANDROID_KEYSTORE_BASE64` (nội dung base64 của `upload-keystore.jks`)
  - `ANDROID_STORE_PASSWORD`
  - `ANDROID_KEY_ALIAS` (`mirouter`)
  - `ANDROID_KEY_PASSWORD`
- Trong `.github/workflows/release.yml` (job `build-android`):
  - Thêm bước kiểm tra bắt buộc `ANDROID_KEYSTORE_BASE64` phải tồn tại (fail sớm nếu thiếu, **tuyệt đối không phát hành APK ký debug ngẫu nhiên**).
  - Giải mã `ANDROID_KEYSTORE_BASE64` ra `mobile-app/android/app/upload-keystore.jks` và tạo `mobile-app/android/key.properties` ngay trước bước `flutter build apk --release`.
  - Thêm bước xác minh chứng chỉ ký của APK đầu ra (`keytool -printcert -jarfile ...`) đảm bảo không chứa `CN=Android Debug`.

### 2.5. Tăng cường kiểm tra chữ ký trong `.agents/skills/deploy-app/scripts/deploy.ps1`
- Trước khi upload APK cục bộ trong `deploy.ps1`, tự động kiểm tra sự tồn tại của `mobile-app/android/key.properties` và kiểm chứng APK không ký bằng `Android Debug`.

---

## 3. Lưu ý quan trọng cho lần chuyển đổi duy nhất trên điện thoại

- Vì bản `v1.2.0` đang cài trên điện thoại được ký bằng khóa `debug` cũ, bạn chỉ cần **gỡ cài đặt bản cũ 1 lần duy nhất**, sau đó cài bản phát hành mới có chữ ký Release chuẩn (VD `v1.2.2`).
- **Từ bản `v1.2.2` trở đi (`v1.2.2` → `v1.2.3` → `v2.0.0`...)**: cả build cục bộ lẫn GitHub Actions đều ký bằng **1 chứng chỉ SHA-256 cố định duy nhất** → cập nhật In-App OTA sẽ cài đè mượt mà 100%, giữ nguyên toàn bộ mật khẩu router & dữ liệu ứng dụng, không bao giờ còn lỗi xung đột gói nữa.

---

## 4. Kế hoạch kiểm chứng sau khi triển khai

1. Build `flutter build apk --release` cục bộ → chạy `keytool -printcert -jarfile mobile-app/build/app/outputs/flutter-apk/app-release.apk` xác nhận:
   - Owner là chứng chỉ Release `Mi Router AX3000` (KHÔNG phải `CN=Android Debug`).
   - Ghi nhận mã vân tay `SHA-256` cố định để đối chiếu với bản CI GitHub Actions.
2. Kiểm tra `git status` đảm bảo `upload-keystore.jks` và `key.properties` **hoàn toàn bị `.gitignore` bỏ qua**, không bị lộ lên Git.
3. Chạy `gh secret list` xác nhận đủ 4 secrets đã có trên GitHub repository.
4. `flutter analyze --no-fatal-infos` & `flutter test` → PASS.
