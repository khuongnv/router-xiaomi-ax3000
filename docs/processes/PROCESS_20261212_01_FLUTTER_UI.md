# 📦 PROCESS: Triển Khai DeviceBlockService & Chặn Thiết Bị 2 Tầng Trên Flutter

- **Liên kết Plan**: `docs/plans/PLAN_20261212_01_FLUTTER_UI.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/router/device_block_service.dart`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`

---

## 1. Danh Sách Tệp Thay Đổi
- `[Created]` `mobile-app/lib/data/router/device_block_service.dart`:
  - Tách models bất biến (`DeviceItem`, `RouterBlockDiagnostics`, `DevicesSnapshot`, `BlockMode`) và service `DeviceBlockService`.
  - Cài đặt chuẩn hóa MAC (`normalizeMac`), phát hiện MAC ngẫu nhiên LAA (`isLocallyAdministeredMac`), merge dữ liệu không phân biệt hoa/thường (`parseSnapshot`).
  - Hỗ trợ `blockDevice` 2 chế độ (`BlockMode.full` = WAN + Wi-Fi Blacklist, `BlockMode.wanOnly` = chỉ WAN) với kiểm tra bảo vệ Whitelist, và `unblockDevice`/`unblockAll` gỡ đồng bộ cả 2 tầng.
- `[Modified]` `mobile-app/lib/ui/screens/devices_screen.dart`:
  - Sử dụng `DeviceBlockService(widget.api)` thay vì gọi rời rạc.
  - Thêm banner chẩn đoán Liquid Glass (hiển thị khi router ở AP Mode, bật IPv6, tắt Wi-Fi Blacklist hoặc đang dùng Whitelist).
  - Hiển thị badge trạng thái chi tiết (`Chặn Wi-Fi + WAN`, `Chỉ chặn WAN`, `Vẫn online`, `MAC ngẫu nhiên ⓘ` kèm hộp thoại giải thích, nút nâng cấp `+ Chặn Wi-Fi`).
  - Thêm Bottom Sheet chọn kiểu chặn (**Chặn toàn diện** vs **Chỉ chặn Internet WAN**) khi bấm Chặn trên thiết bị Wi-Fi.
- `[Modified]` `mobile-app/test/widget_test.dart`:
  - Bổ sung 3 bộ unit test cho `DeviceBlockService` (`normalizeMac`, `isLocallyAdministeredMac`, `parseSnapshot`).

## 2. Xác Minh
- `flutter analyze --no-fatal-infos`: **PASS** (0 errors, 0 warnings).
- `flutter test`: **PASS** (`6/6` tests).
