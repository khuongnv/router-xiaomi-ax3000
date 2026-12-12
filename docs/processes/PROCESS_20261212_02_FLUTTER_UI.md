# 📦 PROCESS: Hiển Thị Thời Gian Cuối Sử Dụng Mạng Trên Flutter Mobile App

- **Liên kết Plan**: `docs/plans/PLAN_20261212_02_FLUTTER_UI.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/core/utils/formatters.dart`, `mobile-app/lib/data/storage/device_activity_store.dart`, `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/dashboard_screen.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `mobile-app/lib/core/utils/formatters.dart`: Bổ sung `formatLastSeen(DateTime?, {DateTime? now})`.
- `[Created]` `mobile-app/lib/data/storage/device_activity_store.dart`: Lưu/đọc lịch sử `lastSeen` theo MAC trong `SharedPreferences` (LRU tối đa 500 MAC).
- `[Modified]` `mobile-app/lib/data/router/device_block_service.dart`: Bổ sung `lastSeenAt`, `sessionSeconds` vào `DeviceItem`, gọi `misystem/status`, ghi nhận qua `DeviceActivityStore` và sắp xếp ưu tiên Online -> Offline gần nhất.
- `[Modified]` `mobile-app/lib/ui/screens/dashboard_screen.dart`: Tự ghi nhận `lastSeen` cho các thiết bị đang online mỗi lần load Dashboard.
- `[Modified]` `mobile-app/lib/ui/screens/devices_screen.dart`: Hiển thị dòng thời gian cuối sử dụng mạng với icon `Icons.schedule_rounded` trong mỗi `GlassCard`.
- `[Modified]` `mobile-app/test/widget_test.dart`: Bổ sung unit test cho `formatLastSeen` và `parseSnapshot` (last-seen & sorting).
