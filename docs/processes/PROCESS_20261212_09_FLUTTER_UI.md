# PROCESS 20261212-09 — FLUTTER UI: Thêm thiết bị mới ở chế độ Whitelist (Ghép nối nhanh 3 phút & Nhập MAC thủ công)

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_09_FLUTTER_UI.md`
- **Phụ trách**: `flutter-ui-specialist`, `router-api-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **`mobile-app/lib/data/router/device_block_service.dart`**:
   - Bổ sung `parseAndFormatMac(raw)` (hỗ trợ `:`, `-`, `.`, hoặc 12 ký tự hex liền nhau), `addManualMacToWhitelist()`, `loadCurrentWhitelistMacs()`, `openPairingWindow()` (`enable=0&model=1`), `closePairingWindow()` (`enable=1&model=1`), và `fetchOnlineDevicesForPairing()`.
2. **`mobile-app/lib/data/storage/device_activity_store.dart`**:
   - Bổ sung `loadPairingExpiresAt()` / `savePairingExpiresAt()` chống quên khoá lại Whitelist nếu tắt app giữa chừng.
3. **Tạo mới `mobile-app/lib/ui/widgets/add_whitelist_device_sheet.dart`**:
   - Liquid Glass Bottom Sheet 2 tab:
     - **Ghép nối nhanh**: mở cửa tạm 3 phút, đếm ngược trực tiếp + thanh tiến độ, tự quét máy mới mỗi 3 giây, nút `+ Duyệt` 1 chạm, tự khoá lại khi hết giờ, huỷ sạch `Timer` trong `dispose()` và xác nhận khoá lại qua `PopScope` khi đóng sheet.
     - **Nhập MAC**: hỗ trợ nút Dán từ Clipboard, xem trước MAC chuẩn hoá, cảnh báo MAC ngẫu nhiên (LAA) và thêm thẳng không cần mở cửa Wi-Fi.
4. **`mobile-app/lib/ui/screens/devices_screen.dart`**:
   - Thêm nút pill **`+ Thêm`** màu xanh trên Header Strip (và mục trong menu `⋯`) khi ở chế độ Whitelist.
   - Bổ sung banner cảnh báo nổi bật kèm nút **`Khoá lại`** 1 chạm nếu phát hiện cửa sổ ghép nối đang mở nền hoặc đã hết giờ chưa khoá.
5. **`mobile-app/test/widget_test.dart`**:
   - Thêm unit test cho `DeviceBlockService.parseAndFormatMac()` và `DeviceActivityStore.loadPairingExpiresAt()` / `savePairingExpiresAt()`.

---

## 2. Kết quả kiểm chứng

- `flutter analyze --no-fatal-infos`: **PASS** (Exit 0, 0 lỗi, 0 cảnh báo).
- `flutter test`: **PASS** (`15/15` test thành công).
