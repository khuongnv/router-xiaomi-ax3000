# PLAN 20261220-01 — FLUTTER MOBILE (`mobile/`): Giảm tải bão gọi `/sync` & hiển thị trạng thái kết nối Router tách biệt với sai lệch dữ liệu

- **Ngày lập**: 2026-12-20
- **Phân hệ**: `mobile/` (`lib/data/models/device_models.dart`, `lib/ui/screens/devices_screen.dart`, `lib/core/utils/formatters.dart`)
- **Phụ trách**: `flutter-ui-specialist`, `qa-release-specialist`
- **Plan liên kết**: `docs/plans/PLAN_20261220_01_ROUTER_WEB.md`
- **Trạng thái**: ✅ Đã triển khai (xem `docs/processes/PROCESS_20261220_01_FLUTTER_UI.md`)

---

## 1. Bối Cảnh & Mục Tiêu

Trong bản Flutter v2 (`mobile/`), màn hình `DevicesScreen` hiện đang chạy `_autoSyncTimer` định kỳ **30 giây gọi `POST /api/v1/devices/sync`** (`devices_screen.dart:62-66`) trong khi Backend 24/7 trên Mac M1 Pro đã tự động poll Router mỗi 15 giây.
- Khi người dùng mở app trên nhiều điện thoại hoặc vừa bấm thao tác Cấp phép/Chặn, các lời gọi `POST /sync` định kỳ này tạo thêm áp lực tranh chấp lên LuCI của Router Xiaomi AX3000.
- Ngoài ra, giao diện Mobile cần phân biệt rõ trạng thái **"Router tạm mất kết nối (đang xem dữ liệu SQLite)"** với **"Sai lệch dữ liệu DB ↔ Router"** để tránh gây hoang mang cho người dùng.

---

## 2. Thay Đổi Chi Tiết Trên `mobile/`

1. **`mobile/lib/data/models/device_models.dart`**:
   - Bổ sung trường tùy chọn (tương thích ngược JSON) trên `RouterDiagnostics`:
     - `routerReachable` (`bool`, mặc định `true`)
     - `consecutiveSyncErrors` (`int`, mặc định `0`)
     - `lastSyncError` (`String?`)
     - `autoReconcileEnabled` (`bool`, mặc định `true`)
   - Bổ sung trường tùy chọn trên `DeviceItem`:
     - `syncStatus` (`String`, mặc định `'synced'`)
     - `syncError` (`String`, mặc định `''`)
2. **`mobile/lib/ui/screens/devices_screen.dart`**:
   - Đổi `_autoSyncTimer` (mỗi 20–30 giây) từ `_syncSilent()` (`POST /api/v1/devices/sync`) sang **`_reloadDbOnly()` (`GET /api/v1/devices?source=db`)**:
     - Đọc tức thời từ SQLite (`<70ms`), **0 request dư thừa lên Router**.
     - Chỉ gọi `POST /api/v1/devices/sync` hoặc `/rescan` khi mở app lần đầu, kéo để làm mới (Pull-to-Refresh), hoặc bấm nút **Quét lại Router**.
   - Khi đồng hồ đếm ngược thiết bị hẹn giờ chạm `0`: chờ nhẹ `2 giây` rồi gọi `_reloadDbOnly()` trước; chỉ fallback gọi `_syncSilent()` nếu sau 15 giây vẫn chưa thấy Backend tự khóa.
   - Cập nhật `_buildSyncPill()` (phong cách Liquid Glass):
     - Nếu `routerReachable == false`: hiển thị pill màu hổ phách **`Router tạm bận`** (nhấn vào xem `lastSyncError`), không lẫn với lỗi lệch dữ liệu.
     - Nếu `discrepancyCount > 0`: giữ pill cảnh báo lệch DB ↔ Router như hiện tại.
     - Nếu có thiết bị đang `syncStatus == 'push_failed'`: hiển thị nhãn nhỏ trên thẻ thiết bị để người dùng dễ nhận biết.
3. **`mobile/lib/core/utils/formatters.dart`**:
   - Bổ sung nhãn tiếng Việt cho các action mới trong nhật ký thao tác: `auto_reconcile` (*Tự động đồng bộ DB → Router*), `startup_recovery` (*Tự khóa Whitelist sau khởi động lại*).

---

## 3. Kế Hoạch Kiểm Thử

1. Chạy `flutter analyze --no-fatal-infos` trong `mobile/` → **0 errors, 0 warnings**.
2. Chạy `flutter test` trong `mobile/` → **PASS 100%**.
3. Xác minh thực tế: mở màn hình `DevicesScreen` trong 2 phút không tương tác → kiểm tra log Backend chỉ thấy `GET /api/v1/devices?source=db`, không phát sinh thêm `POST /api/v1/devices/sync` thừa ngoài Poller 15s của Backend.
