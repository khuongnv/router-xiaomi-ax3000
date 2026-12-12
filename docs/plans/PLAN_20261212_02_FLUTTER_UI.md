# 📋 PLAN: Bổ Sung Hiển Thị Thời Gian Cuối Sử Dụng Mạng — Flutter Mobile App

- **Mã kế hoạch**: `PLAN_20261212_02_FLUTTER_UI`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/core/utils/formatters.dart`, `mobile-app/lib/data/storage/device_activity_store.dart`, `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/dashboard_screen.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Mục Tiêu Thiết Kế & Kiến Trúc

Đồng bộ 1-1 logic xác định và hiển thị **"Thời gian cuối sử dụng mạng"** từ Web Lab lên ứng dụng Flutter (Android & iOS) theo chuẩn **Liquid Glass x Apple Music HIG**:
- Không làm rối thẻ thiết bị: hiển thị gọn gàng trong phần phụ thông tin của từng `GlassCard` với icon đồng hồ nhỏ (`Icons.schedule_rounded`), màu phân cấp rõ ràng (Xanh lá khi đang dùng, xám sáng khi offline có mốc thời gian, xám mờ khi chưa ghi nhận).
- Lưu lịch sử `lastSeen` bền vững giữa các lần đóng/mở app bằng `SharedPreferences` (không cần thêm dependency mới!).
- Tự động ghi nhận mốc hoạt động cả khi người dùng đang xem **Tổng quan (`DashboardScreen`)** lẫn **Thiết bị (`DevicesScreen`)**.

---

## 2. Chi Tiết Thay Đổi Từng Tầng

### 2.1. Formatter thời gian: `mobile-app/lib/core/utils/formatters.dart` `[Modify]`
Bổ sung hàm thuần `formatLastSeen(DateTime? lastSeen, {DateTime? now})`:
- Nhận `now` tùy chọn (mặc định `DateTime.now()`) để viết unit test chính xác 100% không phụ thuộc đồng hồ hệ thống.
- Định dạng tiếng Việt:
  - `null` -> `''`
  - `< 1 phút` -> `'Vừa dùng xong'`
  - `< 60 phút` -> `'$m phút trước ($hh:$mm)'`
  - Cùng ngày -> `'Hôm nay, $hh:$mm'`
  - Hôm qua -> `'Hôm qua, $hh:$mm'`
  - Khác -> `'$dd/$MM $hh:$mm'`

### 2.2. Lưu trữ lịch sử hoạt động: `mobile-app/lib/data/storage/device_activity_store.dart` `[Create]`
- Lưu map `{ "AA:BB:CC:...": epochMs }` trong `SharedPreferences` dưới khóa `'device_last_seen_v1'`.
- `Future<Map<String, DateTime>> loadAll()`
- `Future<Map<String, DateTime>> recordOnline(Iterable<String> macs, {DateTime? at})`:
  - Chuẩn hóa MAC `UPPERCASE`, cập nhật thời điểm `at ?? DateTime.now()`.
  - Giới hạn tối đa `500` bản ghi (tự loại bản ghi cũ nhất nếu vượt ngưỡng để không phình bộ nhớ).

### 2.3. Mở rộng Model & Service: `mobile-app/lib/data/router/device_block_service.dart` `[Modify]`
- Bổ sung 2 trường vào `DeviceItem`:
  - `final DateTime? lastSeenAt;` — thời gian sử dụng mạng gần nhất (từ `now` nếu đang online, từ timestamp router nếu firmware có, hoặc từ `DeviceActivityStore`).
  - `final int sessionSeconds;` — thời lượng phiên kết nối (giây) trích từ `ip[].online` / `statistics.online` / `misystem/status` `dev[].online`.
- Cập nhật `parseSnapshot(...)`:
  - Nhận thêm tham số tùy chọn `Map<String, dynamic> statusResp`, `Map<String, DateTime> cachedLastSeen`, `DateTime? now`.
  - Trích xuất `sessionSeconds` và `routerLastSeen` (nếu firmware có các trường `last_online`, `lastOnline`, `last_seen`, `utime`).
  - Gán `lastSeenAt`:
    - Nếu `online == true` -> `now`
    - Ngược lại -> chọn mốc mới hơn giữa `routerLastSeen` và `cachedLastSeen[mac]`.
  - Sắp xếp danh sách thiết bị:
    1. `online == true` lên đầu (sắp xếp theo tên hoặc phiên).
    2. `online == false` có `lastSeenAt != null` sắp xếp giảm dần theo `lastSeenAt` (vừa dùng gần nhất lên trên).
    3. `online == false` chưa có `lastSeenAt` xuống cuối.
- Cập nhật `loadSnapshot()`:
  - Gọi bổ sung `_safeCall('misystem/status')` để lấy đủ `online` giây.
  - Đọc `DeviceActivityStore.loadAll()`, ghi nhận mọi MAC đang `online == 1` qua `DeviceActivityStore.recordOnline(...)` rồi trả `DevicesSnapshot`.

### 2.4. Cập nhật UI: `DashboardScreen` & `DevicesScreen`
- `mobile-app/lib/ui/screens/dashboard_screen.dart` `[Modify]`:
  - Trong `_load()`, khi nhận danh sách `s['dev']` đang online, gọi không chặn UI `DeviceActivityStore().recordOnline(macs)` để luôn cập nhật thời gian cuối ngay cả khi người dùng chỉ xem tab Tổng quan.
- `mobile-app/lib/ui/screens/devices_screen.dart` `[Modify]`:
  - Trong mỗi `GlassCard` thiết bị, bổ sung dòng phụ nhỏ gọn (icon `Icons.schedule_rounded` `13dp` + text `11.5dp`):
    - Đang online: `Đang dùng · phiên 2h 15m` (màu `AppColors.good`) hoặc `Đang dùng` nếu `sessionSeconds == 0`.
    - Offline có `lastSeenAt`: `Dùng cuối: Hôm nay, 09:42` *(kèm `· phiên 45m` nếu `sessionSeconds > 0`)* (màu `AppColors.textSecondary`).
    - Offline chưa có `lastSeenAt` nhưng có `sessionSeconds > 0`: `Phiên gần nhất: 1h 20m`.
    - Không có cả hai: `Dùng cuối: Chưa ghi nhận`.

### 2.5. Kiểm thử Unit Test: `mobile-app/test/widget_test.dart` `[Modify]`
Bổ sung unit test cho:
- `formatLastSeen`: test đủ 5 nhánh (`Vừa dùng xong`, `phút trước`, `Hôm nay`, `Hôm qua`, `dd/MM HH:mm`).
- `DeviceBlockService.parseSnapshot`: kiểm tra trích xuất `sessionSeconds` từ `ip[].online` / `statusResp`, merge `cachedLastSeen`, nhận diện timestamp từ router nếu có, và thứ tự sắp xếp (Online -> Offline dùng gần nhất -> Chưa ghi nhận).

---

## 3. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/lib/core/utils/formatters.dart` | `[Modify]` | Thêm `formatLastSeen(DateTime?, {DateTime? now})` |
| `mobile-app/lib/data/storage/device_activity_store.dart` | `[Create]` | Lưu/đọc lịch sử `lastSeen` theo MAC trong `SharedPreferences` (giới hạn 500 MAC) |
| `mobile-app/lib/data/router/device_block_service.dart` | `[Modify]` | Thêm `lastSeenAt`, `sessionSeconds`, merge từ router + `DeviceActivityStore`, sắp xếp theo thời gian sử dụng gần nhất |
| `mobile-app/lib/ui/screens/dashboard_screen.dart` | `[Modify]` | Ghi nhận `lastSeen` cho thiết bị online khi load Dashboard |
| `mobile-app/lib/ui/screens/devices_screen.dart` | `[Modify]` | Hiển thị dòng thời gian cuối sử dụng mạng trên từng thẻ thiết bị |
| `mobile-app/test/widget_test.dart` | `[Modify]` | Bổ sung unit tests cho `formatLastSeen` và `parseSnapshot` last-seen/sorting |

---

## 4. Tiêu Chí Nghiệm Thu (Acceptance Criteria)
- Không thêm thư viện ngoài mới (`pubspec.yaml` giữ nguyên sạch sẽ).
- `flutter analyze --no-fatal-infos` đạt 0 errors / 0 warnings.
- Toàn bộ unit tests trong `flutter test` pass 100%.
- Giao diện danh sách thiết bị giữ bố cục Liquid Glass thoáng, không tràn dòng trên màn hình nhỏ Android/iOS.
