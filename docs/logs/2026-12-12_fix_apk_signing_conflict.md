# 📋 Nhật Ký Thực Thi: Cấu hình Android Release Keystore cố định (Local & GitHub Actions)

- **Ngày thực thi**: 2026-12-12
- **Agent chủ trì**: `qa-release-specialist`
- **Kế hoạch liên quan**: `docs/plans/PLAN_20261212_08_BUILD_CONFIG.md`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Tóm Tắt Thay Đổi

- Bảo vệ khóa bí mật trong `.gitignore` (`mobile-app/android/key.properties`, `*.jks`, `*.keystore`) và tạo `mobile-app/android/key.properties.example`.
- Khởi tạo Release Keystore cố định (`upload-keystore.jks`, alias `mirouter`, hạn tới `2054`, SHA-256 `964f7c16...`) và cấu hình `signingConfigs.release` trong `mobile-app/android/app/build.gradle.kts`.
- Đồng bộ đủ 4 secrets ký Release lên GitHub Actions và cập nhật `.github/workflows/release.yml` + `deploy.ps1` tự xác minh chữ ký V2/V3 bằng `apksigner` (chặn tuyệt đối APK ký `Android Debug`).

---

## 2. Kết Quả Kiểm Chứng

- `git status --short`: 0 khóa bí mật lộ ra Git.
- `gh secret list`: đủ 4 secrets trên `khuongnv/router-xiaomi-ax3000`.
- `flutter build apk --release` + `apksigner verify --print-certs`: **PASS** (khớp 100% SHA-256 `964f7c16a4627d69d33602311b22ac53052b2788f18b6686bfbfeb9e6528d382`).
- Nhật ký thực thi: `docs/processes/PROCESS_20261212_08_BUILD_CONFIG.md`
