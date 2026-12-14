# 📋 Nhật Ký Thực Thi: Tinh chỉnh chuẩn style Liquid Glass, căn giữa 2 tab dock và gom Bảo mật/Cập nhật vào tab Wi-Fi

- **Ngày thực hiện**: 2026-12-14 09:51:30
- **Agent phụ trách**: `flutter-ui-specialist`
- **Yêu cầu gốc**: Khắc phục lỗi UI chưa chuẩn style Liquid Glass trên app v2, sửa lỗi 2 nút tab `Thiết bị` và `Wi-Fi` bị lệch trong thanh điều hướng đáy, và gom các tính năng Khóa vân tay/Face ID, Đổi mật khẩu, Cập nhật ứng dụng (kèm Đăng xuất) vào tab `Wi-Fi` với bố cục tinh tế hơn.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Phân Tích Nguyên Nhân & Giải Pháp
- **Lỗi lệch 2 nút tab `Thiết bị` / `Wi-Fi`**: Trong `FloatingGlassNavBar`, `Row` nằm trong `Stack` không được bọc bởi `Positioned.fill` nên bị dồn lên mép trên (`topStart`) thay vì căn giữa dọc bên trong viên thuốc kính. Đã khắc phục bằng `Positioned.fill` + `Row(crossAxisAlignment: CrossAxisAlignment.stretch)` + `Center`, giới hạn chiều rộng tối đa `320dp` căn giữa và dùng con trượt `AppColors.pill` chuẩn Apple Music HIG.
- **Màu Material 3 lạc tông**: `ColorScheme.fromSeed` sinh màu nền nâu/tím nhạt trên chip, dropdown và nút tonal. Đã thay bằng `ColorScheme.dark` AMOLED thuần (`#000000` / `#161618` / `#1C1C1E`) kèm viền phản quang `0.75dp` đồng bộ toàn app.
- **Bố cục tab `Wi-Fi` & `Thiết bị`**:
  - Chuyển toàn bộ **Khóa Face ID/Vân tay**, **Đổi mật khẩu quản trị** (Bottom Sheet Liquid Glass), **Cập nhật ứng dụng (GitHub Releases)** và **Đăng xuất** sang nhóm **Bảo mật & Ứng dụng** chuẩn iOS Settings ngay trong tab `Wi-Fi` (kèm chấm báo cập nhật trên icon tab `Wi-Fi` ở thanh dock).
  - Rút gọn tab `Wi-Fi` với **1 thẻ Hero QR Share duy nhất** ở đầu trang và danh sách **Cấu hình băng tần** gập gọn (`AnimatedCrossFade` + `CupertinoSwitch`).
  - Làm sạch tab `Thiết bị` chỉ tập trung quản lý thiết bị: thêm thanh trượt Segmented Control mượt mà (`Quản lý` / `Hàng chờ` / `Nhật ký`), bộ lọc dạng glass pill thay cho `ChoiceChip` M3, và nút hành động dạng tinted glass pill tinh tế.
- **Đơn giản hóa màn hình Đăng nhập (`login_screen.dart`)**: Bỏ ô URL & tên đăng nhập (`admin` và URL HTTPS mặc định tự động nạp ngầm; hỗ trợ nhấn giữ logo nếu cần đổi server), đặt logo `app_icon.png` cỡ lớn `112×112` bo tròn tỏa sáng trung tâm kèm duy nhất ô nhập **Mật khẩu quản trị** và nút **Đăng nhập**.

## 2. Danh Sách Tệp Thay Đổi
- `[Modified]` `mobile/lib/core/theme/app_theme.dart`
- `[Modified]` `mobile/lib/ui/widgets/floating_glass_nav_bar.dart`
- `[Modified]` `mobile/lib/ui/screens/home_shell.dart`
- `[Modified]` `mobile/lib/ui/screens/wifi_screen.dart`
- `[Modified]` `mobile/lib/ui/screens/devices_screen.dart`
- `[Modified]` `mobile/lib/ui/screens/login_screen.dart`
- `[Modified]` `mobile/test/widget_test.dart`

## 3. Kiểm Thử & Xác Minh
- `flutter analyze --no-fatal-infos`: **0 lỗi, 0 cảnh báo**.
- `flutter test`: **6/6 test pass**.
- `flutter build apk --release --split-per-abi`: **Thành công** (`app-arm64-v8a-release.apk` 20.0 MB, ký bằng Release Keystore cố định).

## 4. Bước Tiếp Theo
- Khi người dùng xác nhận ưng giao diện mới, có thể nâng phiên bản lên `v2.0.1+3` và đẩy tag `v2.0.1` lên GitHub Releases để test luôn tính năng tự động cập nhật In-App OTA từ bản `v2.0.0` đang cài trên máy!
