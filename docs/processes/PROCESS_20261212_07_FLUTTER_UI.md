# PROCESS 20261212-07 — FLUTTER UI: Chuẩn hoá Tab Thiết bị (4 cột cố định + Rescan) & Đồng bộ Style Liquid Glass cho WiFi và Hệ thống

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_07_FLUTTER_UI.md`
- **Phụ trách**: `flutter-ui-specialist`, `qa-release-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **Lưu cache chế độ lọc gần nhất (`mobile-app/lib/data/storage/device_activity_store.dart`)**:
   - Bổ sung `loadLastWhitelistMode({bool defaultValue = true})` và `saveLastWhitelistMode(bool isWhitelist)` để giao diện khởi tạo đúng chế độ ngay từ frame đầu tiên (mặc định Whitelist).
2. **Chuẩn hoá Tab Thiết bị (`mobile-app/lib/ui/screens/devices_screen.dart`)**:
   - Mặc định khởi tạo hướng Whitelist + nạp cache chế độ, hiển thị `...` khi chưa tải xong lần đầu thay vì nháy `Blacklist · 0 chặn`.
   - Đồng nhất **4 cột cố định** trong `GlassStatFilterBar` (`Tất cả`, `Online`, `Cho phép`, `Chưa phép` lọc theo `isAllowedInMode`) cho **cả Whitelist và Blacklist** → 0 giật layout khi tải hoặc đổi chế độ.
   - Bổ sung thao tác **`Rescan`** trực diện trong tab **`Chưa phép`** (thanh hành động mảnh phía trên danh sách, nút trong trạng thái trống và mục trong menu `⋯`) để xoá danh sách ẩn cục bộ (`restoreHiddenDevices`) và quét lại toàn bộ danh sách từ router.
3. **Nâng cấp Tab WiFi (`mobile-app/lib/ui/screens/wifi_screen.dart`)**:
   - Thêm Header Strip 1 dòng ở đỉnh (trạng thái Band Steering & số băng tần đang phát).
   - Thiết kế lại `_WifiCard` chuẩn Liquid Glass x Apple HIG: avatar tròn màu băng tần (`2.4 GHz` cam / `5 GHz` xanh), `CupertinoSwitch` tỷ lệ `0.84` thay `Switch` Material, ô input mảnh gọn, thanh 3 phân đoạn kính mờ (`Thấp · Vừa · Mạnh`) thay `DropdownButton` công suất, hàng `Ẩn tên Wi-Fi (SSID)` dùng `CupertinoSwitch` thay `Checkbox`, nút `Áp dụng cấu hình` full-width gọn gàng.
4. **Nâng cấp Tab Hệ thống (`mobile-app/lib/ui/screens/system_screen.dart`)**:
   - Gom `Model + Firmware + SN/MAC/Uptime` thành **1 Hero Router Card** duy nhất và gom `WAN + LAN + DHCP` thành **1 Grouped Glass Card** phân tách bởi `Divider(thickness: 0.5)` → tiết kiệm >220dp chiều cao, đưa mục **Kiểm soát truy cập Wi-Fi** lên ngay gần tầm nhìn.
   - Đồng bộ mặc định chế độ lọc từ cache (mặc định Whitelist).
   - Bổ sung **App Icon** (`assets/images/app_icon.png`) bo góc squircle vào thẻ `Ứng dụng & Cập nhật`, đồng bộ ô nhập `Tên router` cao `42dp`, và đổi nút `Khởi động lại router` sang phong cách kính đỏ mờ tinh tế chuẩn AMOLED.
5. **Cập nhật kiểm thử (`mobile-app/test/widget_test.dart`)**:
   - Bổ sung test xác minh `DeviceActivityStore.loadLastWhitelistMode()` mặc định `true` và lưu/đọc bền vững.

---

## 2. Kết quả kiểm chứng

- `flutter analyze --no-fatal-infos`: **PASS** (Exit 0, 0 lỗi, 0 cảnh báo).
- `flutter test`: **PASS** (`13/13` test thành công).
