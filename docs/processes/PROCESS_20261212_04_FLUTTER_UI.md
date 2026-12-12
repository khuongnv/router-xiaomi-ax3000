# 📦 PROCESS: Nút Dọn Thiết Bị Offline (Clean) Trên Flutter Mobile App

- **Liên kết Plan**: `docs/plans/PLAN_20261212_04_FLUTTER_UI.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/storage/device_activity_store.dart`, `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `mobile-app/lib/data/storage/device_activity_store.dart`: Thêm `loadHiddenMacs()`, `hideMacs()` (dọn kèm `lastSeen`), `unhideMacs()`, `clearHiddenMacs()` trong `SharedPreferences` (`device_hidden_macs_v1`).
- `[Modified]` `mobile-app/lib/data/router/device_block_service.dart`: Thêm `DeviceItem.isCleanable`, `DevicesSnapshot.hiddenCount`, lọc `hiddenMacs` trong `parseSnapshot()`, auto-unhide trong `loadSnapshot()`, `cleanOfflineDevices()`, `restoreHiddenDevices()`.
- `[Modified]` `mobile-app/lib/ui/screens/devices_screen.dart`: Thêm nút `Dọn offline (N)` (icon `Icons.cleaning_services_rounded`) và nút phụ `Hiện lại (M)`.
- `[Modified]` `mobile-app/test/widget_test.dart`: Thêm unit test xác nhận chỉ ẩn thiết bị offline không có rule, luôn bảo vệ máy online / Whitelist / Blacklist.
