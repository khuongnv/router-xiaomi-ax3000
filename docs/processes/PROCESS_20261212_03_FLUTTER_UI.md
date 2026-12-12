# 📦 PROCESS: Chuyển Đổi Blacklist ↔ Whitelist & CupertinoSwitch Trên Flutter

- **Liên kết Plan**: `docs/plans/PLAN_20261212_03_FLUTTER_UI.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `mobile-app/lib/data/router/device_block_service.dart`:
  - Thêm `whitelisted`, `isAllowedInMode(bool)`, `activeRuleCount`, `SwitchWhitelistResult`.
  - Cài đặt `switchToWhitelist()` (an toàn 3 bước: thêm toàn bộ máy đang online -> xác minh không rỗng -> bật `model=1`), `switchToBlacklist()`, `addToWhitelist()`, `removeFromWhitelist()` (chặn gỡ phần tử cuối cùng), `syncOnlineToWhitelist()`.
- `[Modified]` `mobile-app/lib/ui/screens/devices_screen.dart`:
  - Thêm Liquid Glass Segmented Switcher (`_ModeSegment`) chuyển đổi **Blacklist ↔ Whitelist** kèm dialog liệt kê các thiết bị đang online sẽ được tự động thêm vào Whitelist.
  - Thay nút Chặn/Bỏ chặn bằng **`CupertinoSwitch`** chuẩn Apple HIG (`AppColors.good` khi BẬT, `AppColors.bad` mờ khi TẮT) kèm spinner loading riêng theo từng MAC (`_busyMacs`).
  - Tự chuyển tab lọc & nút `+ Thêm X máy đang online vào Whitelist` theo chế độ đang kích hoạt.
- `[Modified]` `mobile-app/test/widget_test.dart`:
  - Bổ sung unit test cho `parseSnapshot` ở chế độ Whitelist (`model=1`).
