---
name: deploy-app
description: >-
  Deploys and releases a new version of the Mi Router AX3000 Flutter application (Android & iOS).
  Use this skill whenever the user asks to release, deploy, publish, or bump the app version,
  create a new Git release tag, or generate release notes for GitHub Releases auto-update.
---

# 🚀 Deploy App Skill - Quy Trình Phát Hành Phiên Bản Mới

Skill này tự động hóa toàn diện quy trình phát hành kế thừa từ dự án `Ping`, thích ứng cho **Flutter (Android & iOS)** và **Web App (Python)**: kiểm tra cú pháp & test, nâng Semantic Version trong `mobile-app/pubspec.yaml`, build APK cục bộ (tùy chọn), tạo Git Commit + Annotated Tag `vX.Y.Z` và đẩy lên GitHub để kích hoạt `.github/workflows/release.yml` tự động xuất bản Android APK & iOS IPA lên GitHub Releases.

---

## ⚡ Quy Trình 5 Bước Phát Hành Chuẩn

```mermaid
flowchart TD
    S1[1. Pre-flight Check: Python & Flutter Test] --> S2[2. Khởi Tạo Log docs/logs/]
    S2 --> S3[3. Bump SemVer trong pubspec.yaml]
    S3 --> S4[4. Commit, Annotated Tag & Push]
    S4 --> S5[5. GitHub Actions Build Android + iOS & Release]
```

### Bước 1: Kiểm Tra Trước Phát Hành (Pre-flight Checks)
- Rà soát [Release Checklist](./references/release_checklist.md).
- Đảm bảo `git status` sạch và không có `web-app/.env` hay `docs/.telegram`.

### Bước 2: Khởi Tạo Log Truy Vết (`docs/logs/`)
```powershell
powershell -ExecutionPolicy Bypass -File .agents/skills/swarm-dispatch/scripts/init_log.ps1 -TaskSlug "release_v<version>" -TaskTitle "Phát hành phiên bản Mi Router AX3000 v<version>" -AgentName "qa-release-specialist"
```

### Bước 3: Thực Thi Script Deploy Tự Động (`scripts/deploy.ps1`)

#### 1. Phát hành bản vá lỗi (Patch: `1.0.0+1` -> `1.0.1+2`)
```powershell
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 -BumpType patch -ReleaseTitle "Vá lỗi và cải thiện độ ổn định"
```

#### 2. Phát hành bản tính năng mới (Minor: `1.0.0+1` -> `1.1.0+2`)
```powershell
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 -BumpType minor -ReleaseTitle "Bổ sung tính năng mới" -ReleaseNotes "- Nâng cấp quản lý WiFi`n- Cải thiện giao diện Liquid Glass"
```

#### 3. Chạy thử nghiệm không ghi đĩa (Dry Run)
```powershell
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 -BumpType patch -DryRun -SkipTest
```

#### Các tham số của `deploy.ps1`
| Tham số | Ý nghĩa | Mặc định |
| :--- | :--- | :--- |
| `-BumpType` | Loại nâng cấp: `patch`, `minor`, `major`, `custom` | `patch` |
| `-CustomVersion` | Phiên bản chỉ định khi dùng `custom` (VD: `1.2.0`) | `""` |
| `-ReleaseTitle` | Tiêu đề bản phát hành | Tự động |
| `-ReleaseNotes` | Nội dung thay đổi | Trích từ git log |
| `-DryRun` | Chạy mô phỏng, không ghi file, không commit/push | `$false` |
| `-SkipTest` | Bỏ qua `py_compile`, `flutter analyze`, `flutter test` | `$false` |
| `-BuildLocalApk` | Build luôn file `MiRouter-vX.Y.Z.apk` cục bộ và upload nếu có `gh` | `$false` |
| `-SkipPush` | Chỉ commit và tạo tag cục bộ, không push lên GitHub | `$false` |

### Bước 4: Kiểm Tra GitHub Releases & In-App Update
- Theo dõi GitHub Actions tạo bản phát hành tại: `https://github.com/khuongnv/router-xiaomi-ax3000/releases`.
- Mở tab **Hệ thống** trên ứng dụng Flutter -> bấm **Kiểm tra** để xác nhận nhận diện bản cập nhật mới.
