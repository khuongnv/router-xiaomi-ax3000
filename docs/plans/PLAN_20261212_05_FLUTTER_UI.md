# 📋 PLAN: Tải & Cài Đặt Cập Nhật Trực Tiếp Trong Ứng Dụng (In-App OTA UX)

- **Mã kế hoạch**: `PLAN_20261212_05_FLUTTER_UI`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/update/update_service.dart`, `mobile-app/lib/ui/screens/system_screen.dart`, `mobile-app/lib/ui/screens/home_shell.dart`, `mobile-app/test/widget_test.dart`
- **Phụ thuộc**: `PLAN_20261212_05_BUILD_CONFIG` (Native Android `MethodChannel` + `FileProvider`)
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Luồng Trải Nghiệm Người Dùng Mới (1 Chạm — Không Mở Trình Duyệt)

```text
[Có bản mới vX.Y.Z]
   │
   ▼ Bấm "Tải & Cài đặt ngay"
[Tải streaming ngay trong app] ──> Thanh tiến độ % + MB/MB + nút "Huỷ"
   │  (lưu file tạm .apk.part -> tải đủ 100% đổi tên thành MiRouter-vX.Y.Z.apk)
   ▼
[Kiểm tra quyền cài ứng dụng trên Android]
   ├── Đã có quyền ──> Bật thẳng hộp thoại "Cài đặt bản cập nhật?" của Android!
   └── Chưa có quyền ──> Hộp thoại hướng dẫn + nút "Mở Cài đặt"
                         (sau khi bật quay lại, file APK đã tải sẵn -> bấm "Cài đặt ngay" không phải tải lại!)
```

- Trên **iOS** (hoặc nền tảng không phải Android): vẫn tự động fallback mở trang GitHub Releases qua `url_launcher`.

---

## 2. Chi Tiết Thay Đổi Từng Tầng

### 2.1. Tầng Data: `mobile-app/lib/data/update/update_service.dart` `[Modify]`
- Mở rộng `AppRelease`: thêm `final int? apkSizeBytes;` (đọc `asset['size']` từ GitHub Releases API để hiển thị dung lượng gói trước khi tải, VD `50.9 MB`).
- Thêm class `DownloadProgress(int received, int total)` với `double? get fraction`.
- Kết nối `MethodChannel('com.khuongnv.mirouter/updater')`:
  - `Future<String?> getUpdateDir()`
  - `Future<bool> canInstallPackages()`
  - `Future<void> openInstallPermissionSettings()`
  - `Future<void> installApk(String filePath)`
- Cài đặt **Streaming Download có hỗ trợ Huỷ (`DownloadToken`)**:
  - `Future<String> downloadApk(AppRelease release, {required void Function(DownloadProgress) onProgress, DownloadCancelToken? cancelToken})`:
    1. Lấy thư mục tải từ `getUpdateDir()`.
    2. Làm sạch file tên an toàn (`MiRouter-v<version>.apk`) và xóa các file `.apk` / `.part` cũ trong thư mục cập nhật để không chiếm bộ nhớ máy.
    3. Nếu đúng file `MiRouter-v<version>.apk` đã tải đủ dung lượng trước đó (khớp `apkSizeBytes`) → **tái sử dụng ngay không phải tải lại**!
    4. Dùng `http.Client().send(http.Request('GET', Uri.parse(apkUrl)))` đọc từng chunk ghi thẳng ra file `.apk.part` (không nạp 50MB vào RAM!), báo tiến độ mượt mỗi ~100ms, nếu người dùng bấm Huỷ thì đóng client & xóa file `.part`.
    5. Khi tải xong: flush + close sink, đổi tên `.apk.part` → `.apk` và trả về đường dẫn file.
- Thêm helper thuần `sanitizeVersionFileName(String version)` để viết unit test.

### 2.2. Tầng UI: `mobile-app/lib/ui/screens/system_screen.dart` `[Modify]`
- Tự động kiểm tra bản cập nhật **âm thầm 1 lần** khi mở tab Hệ thống (không hiện lỗi nếu đang mất mạng Internet/chỉ có mạng LAN router).
- Nâng cấp thẻ **Ứng dụng & Cập nhật** (`GlassCard`):
  - Khi phát hiện bản mới (`_latestRelease != null`):
    - Hiển thị tiêu đề `Có bản mới vX.Y.Z` + dung lượng (`50.9 MB`) + ghi chú phát hành (giới hạn chiều cao / thu gọn gọn gàng).
    - **Trạng thái 1 — Chưa tải**: nút chính **`Tải & Cài đặt ngay`** (trên Android) / **`Mở GitHub Release`** (trên iOS).
    - **Trạng thái 2 — Đang tải**: hiển thị `LinearProgressIndicator(value: fraction)` bo tròn + text `Đang tải 45% · 22.8 / 50.9 MB` + nút **`Huỷ`**.
    - **Trạng thái 3 — Đã tải xong (`_downloadedApkPath != null`)**:
      - Tự động kiểm tra quyền `canInstallPackages()`:
        - Nếu đã có quyền → gọi `installApk(path)` bật ngay trình cài đặt Android.
        - Nếu chưa có quyền → mở hộp thoại giải thích thân thiện kèm nút **`Mở Cài đặt`** (`openInstallPermissionSettings()`).
      - Hiển thị nút **`Cài đặt ngay`** (để người dùng quay lại từ Cài đặt bấm cài ngay lập tức không phải tải lại!).
- Đảm bảo `dispose()` tự động gọi `_cancelToken?.cancel()` nếu người dùng rời màn hình khi đang tải dở.

### 2.3. Tùy chọn tinh tế trên `mobile-app/lib/ui/screens/home_shell.dart` `[Modify]`
- Kiểm tra cập nhật âm thầm 1 lần khi vào `HomeShell`: nếu có phiên bản mới, hiển thị chấm thông báo nhỏ (badge) trên biểu tượng tab **Hệ thống** ở `FloatingGlassNavBar` (hoặc truyền xuống `SystemScreen` để hiển thị ngay không phải chờ bấm "Kiểm tra").

### 2.4. Kiểm thử Unit Test: `mobile-app/test/widget_test.dart` `[Modify]`
Bổ sung unit test cho:
- `UpdateService.sanitizeVersionFileName` (loại ký tự lạ, sinh tên file `MiRouter-v1.1.0.apk` an toàn).
- `DownloadProgress.fraction` (tính % chính xác, xử lý `total <= 0`).

---

## 3. Danh Sách Tệp Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/lib/data/update/update_service.dart` | `[Modify]` | Streaming download có tiến độ & huỷ, tái sử dụng file đã tải, tích hợp `MethodChannel` cài đặt APK |
| `mobile-app/lib/ui/screens/system_screen.dart` | `[Modify]` | UI tiến độ tải ngay trong `GlassCard`, luồng cấp quyền Android mượt, nút `Cài đặt ngay` & tự kiểm tra cập nhật |
| `mobile-app/lib/ui/screens/home_shell.dart` | `[Modify]` | Kiểm tra cập nhật âm thầm khi vào app & báo badge nhỏ trên tab Hệ thống |
| `mobile-app/test/widget_test.dart` | `[Modify]` | Unit test cho `sanitizeVersionFileName` & `DownloadProgress` |

---

## 4. Tiêu Chí Nghiệm Thu
- Không thêm dependency thứ 3 vào `pubspec.yaml`.
- `flutter analyze --no-fatal-infos` đạt 0 errors / 0 warnings, `flutter test` pass 100%, `flutter build apk --release` build thành công trên Android.
- Trên điện thoại Android: bấm **Tải & Cài đặt ngay** → thấy thanh `%` chạy ngay trong app → tự bật hộp thoại **Cài đặt bản cập nhật** của Android mà không mở trình duyệt.
