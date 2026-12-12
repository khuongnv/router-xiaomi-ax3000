# PLAN 20261212-07 — FLUTTER UI: Chuẩn hoá Tab Thiết bị (4 cột cố định + Rescan) & Đồng bộ Style Liquid Glass cho WiFi và Hệ thống

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `mobile-app/` (Flutter Android & iOS)
- **Phụ trách**: `flutter-ui-specialist`, `lead-architect`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Bối cảnh & Các điểm cần khắc phục

1. **Tab Thiết bị (`DevicesScreen`) bị giật đổi bố cục khi tải dữ liệu**:
   - `_diag` hiện khởi tạo mặc định là Blacklist (`wifiFilterEnabled: false, wifiFilterMode: 0`), khiến ngay khi vừa mở tab bộ lọc dựng **3 cột** (`Tất cả · Online · Đang chặn`) và header hiện `Blacklist · 0 chặn`, rồi vài trăm mili-giây sau khi router phản hồi mới giật sang **4 cột** (`Tất cả · Online · Cho phép · Chưa phép`) của Whitelist.
   - Chế độ Blacklist và Whitelist đang dùng 2 cấu trúc tab khác nhau (3 cột vs 4 cột), làm trải nghiệm thiếu nhất quán.
2. **Thiếu thao tác `Rescan` trực tiếp trong danh sách `Chưa phép`**:
   - Sau khi người dùng bấm `Dọn` để ẩn các thiết bị offline cũ, danh sách `Chưa phép` bị trống hoặc thiếu các máy cũ và nút `Hiện lại` lại đang giấu trong menu `⋯`. Cần có nút **Rescan** trực diện ngay trong tab `Chưa phép` để xoá danh sách ẩn cục bộ và quét khôi phục toàn bộ thiết bị theo router.
3. **Tab `WiFi` (`WifiScreen`) chưa đồng bộ ngôn ngữ Liquid Glass x Apple HIG**:
   - Đang dùng lẫn các widget Material cũ: `Switch`, `DropdownButton` (công suất `min/mid/max`), `Checkbox` (`Ẩn SSID`), và ô nhập liệu dày cồng kềnh.
4. **Tab `Hệ thống` (`SystemScreen`) quá dài & chưa tinh tế**:
   - Xếp chồng **5 `StatCard` full-width** liên tiếp (`Model`, `Firmware`, `WAN`, `LAN`, `DHCP`) chiếm hơn 500dp trước khi thấy các mục điều khiển (`Kiểm soát truy cập Wi-Fi`, `Tên router`, `Ứng dụng & Cập nhật`).
   - Nút `Khởi động lại router` dạng khối đỏ đặc 50dp khá gắt trên nền AMOLED `#000000`.

---

## 2. Phương án thiết kế chi tiết

### 2.1. Đồng nhất Tab Thiết bị — Mặc định Whitelist, 4 cột cố định cho cả 2 chế độ & nút `Rescan`

#### A. `mobile-app/lib/data/storage/device_activity_store.dart`
- Bổ sung 2 hàm nhẹ lưu/đọc chế độ lọc gần nhất (`last_filter_is_whitelist`, mặc định `true` nếu chưa có cache) trong `SharedPreferences`:
  - `loadLastWhitelistMode({bool defaultValue = true})`
  - `saveLastWhitelistMode(bool isWhitelist)`
- Mục tiêu: Khi vừa mở tab Thiết bị hoặc Hệ thống, giao diện dựng ngay đúng chế độ người dùng đang dùng (mặc định là Whitelist), loại bỏ hoàn toàn hiện tượng nháy sai chế độ lúc mới tải.

#### B. `mobile-app/lib/ui/screens/devices_screen.dart`
1. **Khởi tạo mặc định theo hướng Whitelist**:
   - Khởi tạo `_diag` mặc định `wifiFilterEnabled: true, wifiFilterMode: 1` (Whitelist) và nạp ngay cache `loadLastWhitelistMode()` để không bao giờ nháy `Blacklist · 0 chặn`.
   - Sau khi `_load()` nhận dữ liệu thật từ router, tự động lưu `saveLastWhitelistMode(_diag.isWhitelistMode)` và đặt cờ `_hasLoaded = true`. Khi chưa tải xong lần đầu, badge hiển thị số rule là `...` thay vì số `0` gây hiểu nhầm.
2. **Chuẩn hoá 4 cột bộ lọc cố định cho CẢ Whitelist lẫn Blacklist**:
   - Luôn hiển thị đúng **4 phân đoạn đồng nhất** trong `GlassStatFilterBar` dù đang ở Whitelist hay Blacklist:
     1. `all` — **Tất cả** (`_all.length`, màu nhấn `AppColors.accent`)
     2. `online` — **Online** (`onlineCount`, màu nhấn `AppColors.good`)
     3. `allowed` — **Cho phép** (`_all.where((x) => x.isAllowedInMode(isWl)).length`, màu nhấn `AppColors.blue`)
     4. `denied` — **Chưa phép** (`_all.where((x) => !x.isAllowedInMode(isWl)).length`, màu nhấn `AppColors.bad`)
   - Bỏ hoàn toàn nhánh `_tab == 'blocked'`; mọi thiết bị không được phép (dù do chưa nằm trong Whitelist hay do bị chặn trong Blacklist) đều lọc thống nhất qua `_tab == 'denied'`.
   - Khi chuyển chế độ giữa Whitelist ↔ Blacklist, vị trí, số lượng cột, nhãn và màu sắc của `GlassStatFilterBar` giữ nguyên 100% — **0 giật layout**.
3. **Bổ sung nút `Rescan` ngay trong danh sách `Chưa phép`**:
   - Tạo hàm `_rescanFromRouter()`:
     1. Xoá toàn bộ danh sách thiết bị đã ẩn cục bộ (`await _service.restoreHiddenDevices()`).
     2. Gọi `await _load()` để quét tươi toàn bộ danh sách thiết bị trực tiếp từ router.
     3. Hiển thị thông báo `✓ Đã quét lại toàn bộ danh sách từ router`.
   - **Vị trí hiển thị trực quan**:
     - Khi đang chọn tab **`Chưa phép`** (`_tab == 'denied'`): hiển thị ngay một thanh công cụ mảnh Liquid Glass phía trên danh sách (1 dòng ~34dp): bên trái ghi tóm tắt trạng thái (VD `Đã ẩn N máy offline` hoặc `Danh sách chưa cho phép theo router`), bên phải là nút pill gọn **`Rescan`** (icon `Icons.radar_rounded` / `Icons.sync_rounded`).
     - Trong trường hợp danh sách trống (`list.isEmpty`) ở tab `Chưa phép` (hoặc bất kỳ tab nào có `_hiddenCount > 0`): hiển thị nút **`Rescan từ router`** ngay giữa trạng thái trống để người dùng khôi phục chỉ bằng 1 chạm.
     - Trong menu `⋯` cũng đổi mục `Hiện lại thiết bị đã ẩn` thành **`Rescan toàn bộ từ router`** cho nhất quán.

---

### 2.2. Nâng cấp Tab `WiFi` (`mobile-app/lib/ui/screens/wifi_screen.dart`) theo chuẩn Liquid Glass x Apple HIG

1. **Header Strip 1 dòng ở đỉnh** (đồng bộ với `DevicesScreen`):
   - Hiển thị trạng thái Band Steering (`● Band Steering: Đang tắt / Đang bật`) và số băng tần đang phát (`2/2 đang phát`), thay cho khối `LƯU Ý` thô phía dưới.
2. **Thẻ từng băng tần Wi-Fi (`_WifiCard`) tinh tế hơn**:
   - **Header thẻ**:
     - Avatar tròn `36dp` (`AppColors.accent` cho `2.4 GHz`, `AppColors.blue` cho `5 GHz`), tiêu đề `2.4 GHz` / `5 GHz` (`16sp`, `w700`), badge phụ gọn (`wl1 · Kênh 6` hoặc `Đang tắt`).
     - Thay `Switch` Material bằng `Transform.scale(scale: 0.84, child: CupertinoSwitch(...))` đồng bộ 100% với `DevicesScreen`.
   - **Các trường nhập liệu mảnh** (`height ~42dp`, radius `14dp`, nền tối bán trong suốt, viền `0.75dp` `AppColors.rim`, font `13.5sp`):
     - `Tên mạng (SSID)`, `Mật khẩu Wi-Fi` (nút mắt gọn), `Kênh phát (0 = tự động)`.
   - **Công suất phát (`txpwr`) dạng Liquid Glass Segmented Pill**:
     - Thay hoàn toàn `DropdownButton` cũ bằng thanh 3 phân đoạn kính mờ: **`Thấp`** (`min`) · **`Vừa`** (`mid`) · **`Mạnh`** (`max`) với hiệu ứng đàn hồi `Curves.easeOutBack`.
   - **Hàng `Ẩn tên Wi-Fi (SSID)` chuẩn iOS Settings**:
     - Thay `Checkbox` vuông bằng hàng `Row` có mô tả ngắn + `Transform.scale(scale: 0.82, child: CupertinoSwitch(...))`.
   - **Nút hành động**: Nút `Áp dụng cấu hình` full-width cao `42dp` bo tròn viên thuốc gọn gàng, kèm 1 dòng lưu ý nhỏ phía dưới card về việc ngắt kết nối vài giây.

---

### 2.3. Nâng cấp Tab `Hệ thống` (`mobile-app/lib/ui/screens/system_screen.dart`) theo chuẩn Liquid Glass x Apple HIG

1. **Gom 2 `StatCard` phần cứng thành 1 Hero Router Card duy nhất ở đỉnh**:
   - Avatar tròn `42dp` icon router (màu `AppColors.accent`), tiêu đề Model (`RA80` / tên router), badge Firmware (`fw 1.0.46 · Mới nhất` màu xanh hoặc `Có bản mới` màu cam), phía dưới là 2–3 dòng thông số kỹ thuật gọn (`SN`, `MAC`, `Uptime`) với `FontFeature.tabularFigures()`.
2. **Gom 3 `StatCard` mạng (`WAN`, `LAN`, `DHCP`) thành 1 Grouped Glass Card chuẩn iOS Settings**:
   - Một `GlassCard` duy nhất chứa 3 hàng phân tách bằng đường kẻ siêu mảnh `0.5dp` (`AppColors.rim`):
     - **WAN**: IP + loại kết nối / Gateway / DNS
     - **LAN**: IP cục bộ + Uptime
     - **DHCP**: Badge `Đang bật` / `Đang tắt` + dải cấp phát & lease time
   - Tiết kiệm >220dp chiều cao, giúp mục **Kiểm soát truy cập Wi-Fi** hiển thị ngay gần tầm mắt mà không phải cuộn dài!
3. **Đồng bộ mặc định chế độ lọc trong `SystemScreen`**:
   - Nạp cache `loadLastWhitelistMode()` (mặc định Whitelist) để không nháy sai tab lúc mới mở tab Hệ thống.
4. **Nâng cấp thẻ `Ứng dụng & Cập nhật` & `Tên router`**:
   - Ô nhập `Tên hiển thị` dùng style input mảnh đồng bộ (`42dp`, radius `14dp`).
   - Thẻ `Ứng dụng & Cập nhật` gắn thêm **App Icon** (`assets/images/app_icon.png` bo góc `11dp`, `38x38dp`) bên trái tên app `Mi Router AX3000`, badge phiên bản gọn gàng, giữ nguyên toàn bộ luồng In-App OTA (`v1.2.0`).
5. **Nút `Khởi động lại router` phong cách Liquid Glass Destructive**:
   - Thay nút đỏ đặc chói mắt bằng nút kính đỏ mờ (`AppColors.bad.withValues(alpha: 0.14)`, viền `0.75dp` `AppColors.bad.withValues(alpha: 0.42)`, icon + chữ `AppColors.bad`, cao `46dp`, bo tròn `16dp`), đồng bộ hoàn hảo nền AMOLED `#000000`.

---

### 2.4. Kiểm thử (`mobile-app/test/widget_test.dart`)
- Giữ toàn bộ 12 unit & widget test hiện có.
- Bổ sung test kiểm chứng:
  - Chế độ Blacklist và Whitelist đều dùng chung cấu trúc 4 cột (`Tất cả`, `Online`, `Cho phép`, `Chưa phép`) dựa trên `isAllowedInMode`.
  - Lưu/đọc cache `lastWhitelistMode` (mặc định `true`).

---

## 3. Ràng buộc kỹ thuật

- Không dùng `BackdropFilter` bên trong danh sách cuộn dài (`ListView`) để bảo toàn 60/120 FPS.
- Mọi `TextEditingController` và `DownloadCancelToken` được `dispose()` / `cancel()` đầy đủ.
- Giữ nguyên 100% các API gọi tới Router Xiaomi AX3000 (`RA80`) đã xác minh thực tế.

---

## 4. Kế hoạch kiểm chứng sau khi triển khai

1. `flutter analyze --no-fatal-infos` → 0 lỗi, 0 cảnh báo.
2. `flutter test` → toàn bộ unit & widget test PASS.
3. Kiểm tra bố cục `DevicesScreen`, `WifiScreen`, `SystemScreen` trên độ rộng hẹp `360dp` (0 lỗi overflow).
