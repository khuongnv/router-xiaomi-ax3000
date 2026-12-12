# PROCESS 20261212-06 — FLUTTER UI: Chuyển Blacklist ↔ Whitelist sang Hệ thống & Tối ưu UI Thiết bị trên Mobile

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_06_FLUTTER_UI.md`
- **Phụ trách**: `flutter-ui-specialist`, `qa-release-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **Tạo widget mới `mobile-app/lib/ui/widgets/glass_stat_filter_bar.dart`**:
   - Xây dựng `GlassStatFilterBar` & `StatFilterOption` theo phong cách **Liquid Glass x Apple Music HIG** (nền `#121214`, viền `0.75dp` `AppColors.rim`, con trượt chuyển động đàn hồi `Curves.easeOutBack`, số đếm `tabularFigures` ở trên và nhãn ngắn gọn ở dưới).
   - Chia đều vừa khít chiều ngang mọi màn hình mobile (từ 360dp trở lên), không dùng `ChoiceChip` Material 3 và bỏ toàn bộ emoji.
2. **Cập nhật `mobile-app/lib/ui/screens/home_shell.dart`**:
   - Truyền callback `onOpenSystem: () => setState(() => _idx = 3)` vào `DevicesScreen` để chuyển nhanh sang tab Hệ thống khi chạm vào nhãn chế độ lọc.
3. **Cập nhật `mobile-app/lib/ui/screens/system_screen.dart`**:
   - Bổ sung mục **Kiểm soát truy cập Wi-Fi (Chế độ lọc MAC)** dùng `DeviceBlockService` với segmented pill `Blacklist` (`Icons.block_rounded`) / `Whitelist` (`Icons.verified_user_rounded`).
   - Giữ nguyên quy trình chuyển Whitelist an toàn 3 bước (nạp snapshot mới nhất để lấy danh sách máy online tươi, hiển thị xác nhận, thêm vào Whitelist rồi mới bật `model=1`), kèm nút `+ Thêm N máy đang online vào Whitelist` và cảnh báo liên quan.
4. **Tái thiết kế `mobile-app/lib/ui/screens/devices_screen.dart`**:
   - Loại bỏ hoàn toàn khối chuyển chế độ `Blacklist ↔ Whitelist` và `ChoiceChip` khỏi màn Thiết bị.
   - Rút gọn phần đỉnh thành 3 hàng siêu mảnh:
     - **Header Strip**: Mode Indicator Pill chỉ đọc (chạm để sang tab Hệ thống) + micro-pill `Dọn (N)` + menu kính mờ `⋯` gom các thao tác phụ (`Hiện lại`, `Bỏ chặn tất cả`, `Thêm máy online vào Whitelist`, `Đổi chế độ lọc`, `Làm mới`).
     - **Compact Search Capsule** (cao 40dp, có nút xoá nhanh `×`, `TextEditingController` được `dispose()` sạch).
     - **`GlassStatFilterBar`**: hợp nhất thống kê & bộ lọc 1 chạm.
   - Thu gọn cảnh báo thành 1 dòng chạm để xem chi tiết.
   - Tinh gọn thẻ thiết bị `_DeviceRowCard`: avatar `36dp` kèm chấm xanh online góc dưới, tên + badge băng tần (`5G · 94%` / `LAN`), dòng `IP · MAC` sắc nét 1 dòng, thời gian dùng gần nhất, `CupertinoSwitch` tỷ lệ `0.84`, chạm vào thẻ mở Bottom Sheet chi tiết & nút **Đổi tên**.
5. **Cập nhật `mobile-app/test/widget_test.dart`**:
   - Bổ sung widget test kiểm chứng `GlassStatFilterBar` hiển thị 4 phân đoạn Whitelist trên màn hình hẹp 360dp không có `ChoiceChip` và không tràn layout.

---

## 2. Kết quả kiểm chứng

- `flutter analyze --no-fatal-infos`: **PASS** (Exit 0, 0 lỗi, 0 cảnh báo).
- `flutter test`: **PASS** (`12/12` test thành công).
