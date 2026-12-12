# 🌿 QUY TẮC QUẢN LÝ GIT BRANCH & PHÁT HÀNH
## Dự án: Mi Router AX3000 (`https://github.com/khuongnv/router-xiaomi-ax3000`)

---

## 1. MÔ HÌNH NHÁNH (GIT BRANCHING MODEL)

| Nhánh | Mục đích | Nguồn tạo | Merge về | Ghi chú |
| :--- | :--- | :--- | :--- | :--- |
| `main` | Bản phát hành chính thức. Mỗi bản release gắn tag `vX.Y.Z`. | Khởi tạo repo | Nhận từ `release/*`, `hotfix/*`, `develop` | Bảo vệ ổn định |
| `develop` | Tích hợp tính năng đang phát triển. | `main` | Nhận từ `feature/*`, `bugfix/*` | Nhánh phát triển chính |
| `feature/*` | Tính năng mới (VD: `feature/mesh-nodes-view`). | `develop` | `develop` | Xóa nhánh local sau khi merge |
| `bugfix/*` | Sửa lỗi trong quá trình phát triển. | `develop` | `develop` | Xóa nhánh local sau khi merge |
| `hotfix/*` | Vá lỗi khẩn cấp trên bản chính thức. | `main` | `main` và `develop` | Tăng patch `vX.Y.(Z+1)` |

---

## 2. QUY CHUẨN COMMIT MESSAGE (CONVENTIONAL COMMITS)

```text
<type>(<scope>): <tiêu đề ngắn gọn bằng tiếng Việt>

<mô tả chi tiết các thay đổi bằng tiếng Việt nếu có>
```

- **Type**: `feat`, `fix`, `refactor`, `perf`, `docs`, `chore`, `test`.
- **Scope**: `web`, `mobile`, `api`, `ui`, `release`, `agents`, `docs`.

---

## 3. QUY TRÌNH PHÁT HÀNH TỰ ĐỘNG (GITHUB ACTIONS RELEASE)

Kế thừa quy trình phát hành từ dự án `Ping`:
1. Kiểm tra `python -m py_compile` (Web App) và `flutter analyze` + `flutter test` (Mobile App).
2. Chạy script `.agents/skills/deploy-app/scripts/deploy.ps1` (tự động nâng `version` trong `mobile-app/pubspec.yaml`, build APK release, tạo commit + annotated tag `vX.Y.Z` và đẩy lên GitHub).
3. GitHub Actions (`.github/workflows/release.yml`) tự động:
   - Chạy kiểm tra Python Web App & unit test Flutter.
   - Biên dịch **Android Release APK** (`MiRouter-vX.Y.Z.apk`).
   - Biên dịch **iOS unsigned archive** (`MiRouter-vX.Y.Z-ios-unsigned.ipa`) trên `macos-latest` (hỗ trợ sideload / ký lại trên macOS hoặc mở rộng sang App Store/TestFlight).
   - Tạo **GitHub Release** tự động kèm release notes và đính kèm toàn bộ artifacts.
4. Người dùng mở tab **Hệ thống** trong ứng dụng Flutter -> bấm **Kiểm tra** để nhận thông báo bản cập nhật mới từ `https://api.github.com/repos/khuongnv/router-xiaomi-ax3000/releases/latest`.
