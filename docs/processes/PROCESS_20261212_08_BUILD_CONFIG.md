# PROCESS 20261212-08 — BUILD CONFIG: Khắc phục lỗi xung đột chữ ký APK khi cài đặt cập nhật In-App OTA

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_08_BUILD_CONFIG.md`
- **Phụ trách**: `qa-release-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **Bảo mật khóa ký trong `.gitignore` & tạo file mẫu `mobile-app/android/key.properties.example`**:
   - Chặn commit `mobile-app/android/key.properties`, `*.jks`, `*.keystore`.
2. **Khởi tạo Release Keystore cố định (cục bộ, không đưa lên Git)**:
   - Tạo `mobile-app/android/app/upload-keystore.jks` (`PKCS12`, `RSA 2048-bit`, alias `mirouter`, hiệu lực đến `29/04/2054`) và `mobile-app/android/key.properties`.
   - Chủ sở hữu chứng chỉ: `CN=Mi Router AX3000, OU=Mobile, O=khuongnv, L=Hanoi, ST=Hanoi, C=VN`
   - Vân tay công khai `SHA-256`: `964f7c16a4627d69d33602311b22ac53052b2788f18b6686bfbfeb9e6528d382`
3. **Cấu hình `signingConfigs.release` trong `mobile-app/android/app/build.gradle.kts`**:
   - Đọc `mobile-app/android/key.properties` để ký `buildTypes.release` bằng Release Keystore cố định (chỉ fallback debug + cảnh báo rõ khi thiếu `key.properties` ở môi trường dev).
4. **Đồng bộ GitHub Actions Secrets & cập nhật `.github/workflows/release.yml`**:
   - Đồng bộ đủ 4 secrets lên repo `khuongnv/router-xiaomi-ax3000`: `ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`.
   - Bổ sung bước giải mã keystore bắt buộc trong job `build-android` (fail sớm nếu thiếu secrets) và bước xác minh chữ ký bằng `apksigner verify --print-certs` để chặn tuyệt đối APK ký bằng `CN=Android Debug`.
5. **Bổ sung kiểm tra chữ ký trong `.agents/skills/deploy-app/scripts/deploy.ps1`**:
   - Chặn build phát hành cục bộ nếu thiếu `key.properties` hoặc APK đầu ra ký bằng `Android Debug`.

---

## 2. Kết quả kiểm chứng

- `git status --short`: xác nhận `upload-keystore.jks` và `key.properties` bị `.gitignore` bỏ qua 100%.
- `gh secret list`: xác nhận đủ 4 secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`).
- `flutter build apk --release`: **PASS** (`50.5 MB`).
- `apksigner verify --print-certs mobile-app/build/app/outputs/flutter-apk/app-release.apk`: **PASS** — `V2 Signer: CN=Mi Router AX3000`, `SHA-256: 964f7c16a4627d69d33602311b22ac53052b2788f18b6686bfbfeb9e6528d382`.
