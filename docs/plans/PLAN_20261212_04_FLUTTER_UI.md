# 📋 PLAN: Bổ Sung Nút Dọn Thiết Bị Offline (Clean) — Flutter Mobile App

- **Mã kế hoạch**: `PLAN_20261212_04_FLUTTER_UI`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/storage/device_activity_store.dart`, `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Mục Tiêu Kiến Trúc & UX (Liquid Glass)

Đồng bộ 1-1 tính năng **🧹 Clean (Dọn thiết bị offline)** từ Web Lab lên ứng dụng Flutter (Android & iOS) mà không cần thêm bất kỳ dependency mới nào:
- Giữ nguyên logic bảo toàn dữ liệu quan trọng: **chỉ dọn** thiết bị đang `offline`, không thuộc `Whitelist` và không thuộc `Blacklist`.
- **Tự động hiện lại** nếu một thiết bị đã dọn kết nối lại (`online == true`).
- Có nút khôi phục nhanh khi cần đối chiếu lịch sử đầy đủ.

---

## 2. Chi Tiết Thay Đổi Từng Tầng

### 2.1. Tầng Storage: `mobile-app/lib/data/storage/device_activity_store.dart` `[Modify]`
Mở rộng `DeviceActivityStore` (dùng chung `SharedPreferences`) để quản lý danh sách MAC đã dọn:
- Khóa lưu: `'device_hidden_macs_v1'` (`List<String>` các MAC đã chuẩn hóa `UPPERCASE`).
- `Future<Set<String>> loadHiddenMacs()`
- `Future<Set<String>> hideMacs(Iterable<String> macs)`: thêm vào danh sách ẩn **và** dọn luôn các MAC đó khỏi `device_last_seen_v1`.
- `Future<Set<String>> unhideMacs(Iterable<String> macs)`: gỡ khỏi danh sách ẩn (dùng cho auto-unhide khi thiết bị online trở lại).
- `Future<void> clearHiddenMacs()`: khôi phục toàn bộ thiết bị đã ẩn.

### 2.2. Tầng Service & Model: `mobile-app/lib/data/router/device_block_service.dart` `[Modify]`
- **Mở rộng `DeviceItem`**:
  - `bool get isCleanable => !online && !whitelisted && !wifiBlocked && !wanBlocked;`
- **Mở rộng `DevicesSnapshot`**:
  - Thêm `final int hiddenCount;` (số thiết bị offline lịch sử đang được ẩn).
- **Cập nhật `parseSnapshot(...)`**:
  - Nhận tham số tùy chọn `Set<String> hiddenMacs = const {}`.
  - Lọc bỏ các `DeviceItem` có `isCleanable && hiddenMacs.contains(d.mac)` và đếm chính xác `hiddenCount`.
- **Cập nhật `loadSnapshot()`**:
  - Đọc `hiddenMacs` từ `activityStore.loadHiddenMacs()`.
  - Auto-unhide: nếu MAC nào trong `hiddenMacs` xuất hiện với `online == 1` hoặc có mặt trong `macfilter` → gọi `activityStore.unhideMacs(...)` để tự hiện lại.
- **Thêm 2 phương thức hành động**:
  - `Future<int> cleanOfflineDevices(List<DeviceItem> devices)`: lọc `devices.where((d) => d.isCleanable)`, lưu vào `activityStore.hideMacs(...)` và trả về số lượng đã dọn.
  - `Future<void> restoreHiddenDevices()`: gọi `activityStore.clearHiddenMacs()`.

### 2.3. Tầng UI: `mobile-app/lib/ui/screens/devices_screen.dart` `[Modify]`
- Thêm hàng nút hành động gọn gàng (chỉ hiển thị khi có thiết bị dọn được hoặc đang có thiết bị ẩn):
  - Nút **`🧹 Dọn offline (N)`** (`FilledButton.tonalIcon` với `Icons.cleaning_services_rounded`): hiện hộp thoại xác nhận rồi gọi `_service.cleanOfflineDevices(_all)` và reload.
  - Nút phụ **`Hiện lại (M)`** (`OutlinedButton` nhỏ gọn khi `_hiddenCount > 0`): khôi phục danh sách thiết bị đã dọn.
- Giữ giao diện Liquid Glass thông thoáng, không chen chật vào thanh tìm kiếm.

### 2.4. Unit Tests: `mobile-app/test/widget_test.dart` `[Modify]`
Bổ sung unit test cho `parseSnapshot` với `hiddenMacs`:
- Thiết bị offline không thuộc Whitelist/Blacklist bị ẩn đúng và tăng `hiddenCount`.
- Thiết bị **đang online** hoặc **thuộc Whitelist/Blacklist** tuyệt đối không bị ẩn kể cả khi MAC có trong `hiddenMacs`.

---

## 3. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/lib/data/storage/device_activity_store.dart` | `[Modify]` | Thêm lưu/đọc/xóa `hiddenMacs` (`device_hidden_macs_v1`) |
| `mobile-app/lib/data/router/device_block_service.dart` | `[Modify]` | Thêm `isCleanable`, `hiddenCount`, auto-unhide khi online, `cleanOfflineDevices()`, `restoreHiddenDevices()` |
| `mobile-app/lib/ui/screens/devices_screen.dart` | `[Modify]` | Thêm nút `🧹 Dọn offline (N)` và `Hiện lại (M)` |
| `mobile-app/test/widget_test.dart` | `[Modify]` | Bổ sung unit test cho `isCleanable` & `hiddenMacs` filtering |
