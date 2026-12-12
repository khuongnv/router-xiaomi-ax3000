# 📋 PLAN: Chuyển Đổi Chế Độ Blacklist ↔ Whitelist — Flutter Mobile App

- **Mã kế hoạch**: `PLAN_20261212_03_FLUTTER_UI`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`
- **Điều kiện tiên quyết**: Đồng bộ 1-1 với luồng API đã xác minh ở `PLAN_20261212_03_ROUTER_WEB`.
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Mục Tiêu Kiến Trúc & Trải Nghiệm (Liquid Glass x Apple Music HIG)

Đưa toàn bộ tính năng chuyển đổi **Blacklist ↔ Whitelist** và tự động đồng bộ thiết bị đang online vào Whitelist lên ứng dụng Flutter (Android & iOS) với giao diện gọn đẹp, an toàn chống tự khóa:
- Mọi logic chuyển chế độ, đồng bộ thiết bị online, kiểm tra chống rỗng / chống xóa thiết bị cuối đều nằm trong `DeviceBlockService` để dễ kiểm thử và tái sử dụng.
- Thanh chuyển chế độ được thiết kế dạng **Segmented Glass Pill** (`GlassCard`) ngay đầu tab **Thiết bị**, màu nhấn trực quan (`AppColors.bad`/`AppColors.accent` cho Blacklist, `AppColors.good` cho Whitelist).

---

## 2. Chi Tiết Thay Đổi Từng Tầng

### 2.1. Tầng Data: `mobile-app/lib/data/router/device_block_service.dart` `[Modify]`
- **Mở rộng `DeviceItem`**:
  - Thêm `final bool whitelisted;` (có mặt trong `macfilter` khi chế độ là Whitelist `model == 1`).
- **Mở rộng `RouterBlockDiagnostics`**:
  - Thêm `final int activeRuleCount;` (số MAC trong danh sách đang kích hoạt).
  - Cập nhật `warnings`:
    - Không còn cảnh báo thừa về "Whitelist không tự đổi sang Blacklist" khi người dùng chủ động quản lý Whitelist; chỉ cảnh báo khi `wifiFilterEnabled == false` hoặc khi ở Whitelist có thiết bị online dùng MAC ngẫu nhiên.
- **Bổ sung hàm chuyển chế độ & quản lý Whitelist**:
  - `Future<SwitchWhitelistResult> switchToWhitelist(List<DeviceItem> devices)`:
    1. Lọc tất cả thiết bị đang `online == true`.
    2. Đọc `xqnetwork/wifi_macfilter_info?model=1` để biết các MAC đã có sẵn trong Whitelist.
    3. Nếu tổng số MAC (đã có + online mới) == `0` → trả lỗi an toàn, không bật Whitelist.
    4. Gọi `GET xqnetwork/edit_device?mac=<MAC>&model=1&option=0&name=<Tên>` cho từng máy online chưa có trong Whitelist.
    5. Xác minh lại `GET xqnetwork/wifi_macfilter_info?model=1` có `macfilter` không rỗng.
    6. Gọi `GET xqnetwork/set_wifi_macfilter?enable=1&model=1`.
    7. Trả về kết quả gồm số thiết bị vừa thêm + trạng thái thành công/lỗi.
  - `Future<Map<String, dynamic>> switchToBlacklist()`:
    - Gọi `GET xqnetwork/set_wifi_macfilter?enable=1&model=0`.
  - `Future<Map<String, dynamic>> addToWhitelist(DeviceItem device)`:
    - Gọi `GET xqnetwork/edit_device?mac=<MAC>&model=1&option=0&name=<Tên>`.
  - `Future<Map<String, dynamic>> removeFromWhitelist(DeviceItem device, int currentWhitelistCount)`:
    - Nếu `currentWhitelistCount <= 1` → trả `{'code': -1, 'msg': 'Không thể gỡ thiết bị cuối cùng trong Whitelist. Hãy chuyển sang Blacklist trước.'}`.
    - Ngược lại gọi `GET xqnetwork/edit_device?mac=<MAC>&model=1&option=1`.
  - `Future<int> syncOnlineToWhitelist(List<DeviceItem> devices)`:
    - Thêm nhanh mọi thiết bị đang `online == true` nhưng chưa có trong Whitelist.

### 2.2. Tầng UI: `mobile-app/lib/ui/screens/devices_screen.dart` `[Modify]`
- **Thanh chuyển chế độ `Blacklist ↔ Whitelist`** (`GlassCard` nhỏ gọn đặt trên dãy `ChoiceChip` lọc):
  - 2 nút chuyển đổi trực quan: **`Blacklist`** và **`Whitelist`**.
  - Hiển thị phụ chú ngắn phía dưới giải thích chế độ đang hoạt động:
    - Blacklist: *"Chặn các thiết bị trong danh sách chặn"*.
    - Whitelist: *"Chỉ cho phép N thiết bị trong danh sách — chặn mọi máy lạ & MAC ngẫu nhiên"*.
- **Hộp thoại xác nhận khi chuyển sang Whitelist**:
  - Liệt kê số lượng & danh sách tên các máy đang online sẽ được tự động đưa vào Whitelist để không bị ngắt mạng (kèm lưu ý nhỏ nếu có thiết bị đang bật MAC ngẫu nhiên).
  - Hiển thị trạng thái đang xử lý (`_switching = true`) tránh bấm lặp trong lúc thêm lần lượt các MAC và kích hoạt Whitelist.
- **Tab lọc & Toggle Switch chuyên nghiệp trên từng thẻ thiết bị**:
  - **Thay nút chữ (`Chặn` / `Bỏ chặn`) bằng Toggle Switch chuẩn Apple HIG (`CupertinoSwitch`)**:
    - Ý nghĩa thống nhất trên cả 2 chế độ: **Gạt BẬT (🟢 `AppColors.good`) = Cho phép Wi-Fi** | **Gạt TẮT (🔴 `AppColors.bad` mờ) = Chặn Wi-Fi**.
    - Ở **Blacklist (`model=0`)**: gạt TẮT → `blockDevice` (`model=0, option=0`), gạt BẬT → `unblockDevice` (`model=0, option=1`).
    - Ở **Whitelist (`model=1`)**: gạt BẬT → `addToWhitelist` (`model=1, option=0`), gạt TẮT → `removeFromWhitelist` (`model=1, option=1`, chặn tắt thiết bị cuối cùng).
    - **Chống bấm lặp & phản hồi mượt**: dùng `Set<String> _busyMacs` hiển thị `CircularProgressIndicator` nhỏ (`18dp`) ngay vị trí toggle trong lúc gửi lệnh tới router; chỉ hỏi xác nhận khi gạt TẮT (ngắt mạng thiết bị), gạt BẬT thực thi nhanh mượt mà.
    - Bố cục thẻ `GlassCard` gọn đẹp hơn hẳn: Avatar trạng thái bên trái | Tên + IP/MAC/Sóng + Tag ở giữa | `CupertinoSwitch` gọn gàng bên phải (nhấn giữ thẻ để đổi tên).
  - **Tab lọc thích ứng theo chế độ**:
    - Khi ở **Blacklist (`model=0`)**: `Tất cả` | `Online` | `🚫 Đang chặn (N)`.
    - Khi ở **Whitelist (`model=1`)**: `Tất cả` | `Online` | `✅ Được phép (N)` | `🚫 Chưa phép (M)` + nút nhanh `+ Thêm máy đang online` khi có máy online chưa nằm trong Whitelist.

### 2.3. Kiểm thử Unit Test: `mobile-app/test/widget_test.dart` `[Modify]`
Bổ sung unit test cho chế độ Whitelist:
- `parseSnapshot` khi `enable=1, model=1`: kiểm tra gắn đúng `whitelisted = true/false`, `wifiBlocked = false`, `diagnostics.isWhitelistMode = true`, `activeRuleCount`.

---

## 3. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/lib/data/router/device_block_service.dart` | `[Modify]` | Thêm `whitelisted`, `switchToWhitelist` (tự đưa online vào trước rồi mới bật), `switchToBlacklist`, `addToWhitelist`, `removeFromWhitelist` (chống xóa phần tử cuối) |
| `mobile-app/lib/ui/screens/devices_screen.dart` | `[Modify]` | Thêm thanh chuyển đổi Blacklist ↔ Whitelist dạng Liquid Glass, dialog xác nhận danh sách online, thay nút chặn bằng `CupertinoSwitch` toggle chuyên nghiệp kèm loading theo từng MAC |
| `mobile-app/test/widget_test.dart` | `[Modify]` | Bổ sung unit test cho `parseSnapshot` ở chế độ Whitelist (`model=1`) |

---

## 4. Tiêu Chí Nghiệm Thu (Acceptance Criteria)
- `flutter analyze --no-fatal-infos` đạt 0 errors / 0 warnings.
- `flutter test` pass 100% toàn bộ test cũ + mới.
- Chuyển `Blacklist → Whitelist` luôn thêm toàn bộ thiết bị đang online và xác minh danh sách không rỗng **trước khi** gọi `set_wifi_macfilter(enable=1, model=1)`.
- Không thể xóa nhầm thiết bị cuối cùng khỏi Whitelist gây tự khóa mạng.
