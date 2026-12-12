# PLAN 20261212-09 — FLUTTER UI: Thêm thiết bị mới ở chế độ Whitelist (Ghép nối nhanh 3 phút & Nhập MAC thủ công)

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `mobile-app/` (Flutter Android & iOS)
- **Phụ trách**: `flutter-ui-specialist`, `router-api-specialist`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Mục tiêu trải nghiệm trên Mobile

Giải quyết triệt để bài toán thêm thiết bị mới khi đang bật **Whitelist** theo phong cách **Liquid Glass x Apple Music HIG**, mang lại **2 phương án** trực quan chỉ với 1 chạm:

1. **Ghép nối nhanh (Mở cửa tạm 3 phút)** — *Khuyên dùng*:
   - Không cần mò tìm địa chỉ MAC trên điện thoại khách hay TV.
   - Bấm mở cửa tạm → máy mới kết nối Wi-Fi bình thường → máy mới hiện lên tức thì ngay trong app → bấm **1 chạm `Duyệt`** → bấm **Khoá lại** (hoặc tự động khoá sau 3 phút).
2. **Nhập địa chỉ MAC thủ công** — *Bảo mật tối đa, không mở cửa Wi-Fi*:
   - Dành cho trường hợp đã biết sẵn MAC (VD: máy in, camera, điện thoại gửi qua tin nhắn).
   - Hỗ trợ nút **Dán (Clipboard)**, tự động định dạng `XX:XX:XX:XX:XX:XX`, cảnh báo MAC ngẫu nhiên (LAA) và thêm thẳng vào Whitelist.

---

## 2. Chi tiết thay đổi theo từng tệp

### 2.1. `mobile-app/lib/data/router/device_block_service.dart`
Bổ sung các phương thức chuẩn hoá và quản lý phiên ghép nối:
- `static String? parseAndFormatMac(String raw)`:
  - Chấp nhận `aa:bb:cc:11:22:33`, `AA-BB-CC-11-22-33`, `aabbcc112233`, `aa.bb.cc.11.22.33` → chuẩn hoá thành `AA:BB:CC:11:22:33`, trả về `null` nếu không hợp lệ (không đủ 12 ký tự hex).
- `Future<Map<String, dynamic>> addManualMacToWhitelist(String rawMac, {String name = ''})`:
  - Validate & chuẩn hoá MAC, gọi `xqnetwork/edit_device?mac=<MAC>&model=1&option=0&name=<Name>`.
- `Future<Map<String, dynamic>> openPairingWindow()`:
  - Tạm tắt bộ lọc MAC mà vẫn giữ nguyên bảng Whitelist (`xqnetwork/set_wifi_macfilter?enable=0&model=1`).
- `Future<Map<String, dynamic>> closePairingWindow()`:
  - Bật lại Whitelist ngay lập tức (`xqnetwork/set_wifi_macfilter?enable=1&model=1`).
- `Future<List<DeviceItem>> fetchOnlineDevicesForPairing(Set<String> existingWhitelistMacs)`:
  - Gọi `misystem/devicelist` (nhẹ, nhanh), trả về danh sách các thiết bị đang online **chưa có trong Whitelist** để hiển thị trực tiếp trong phiên ghép nối.

### 2.2. `mobile-app/lib/data/storage/device_activity_store.dart`
- Bổ sung lưu mốc hết hạn phiên ghép nối (`pairing_expires_at_ms`) trong `SharedPreferences`:
  - `loadPairingExpiresAt()` / `savePairingExpiresAt(DateTime? expiresAt)`
- **Cơ chế chống quên / tắt app giữa chừng**: Nếu người dùng đang mở cửa tạm mà lỡ đóng app, khi mở lại tab Thiết bị:
  - Nếu đã hết giờ mà router vẫn đang `wifiFilterEnabled == false`, hiển thị banner nổi bật màu cam/đỏ kèm nút 1 chạm **`Khoá lại Whitelist ngay`** (không để hở mạng).

### 2.3. `mobile-app/lib/ui/widgets/add_whitelist_device_sheet.dart` *(tạo mới)*
Thiết kế **Liquid Glass Modal Bottom Sheet** (`#1C1C1E`, bo góc trên `24dp`, viền `0.75dp` `AppColors.rim`, hỗ trợ `viewInsets` khi bật bàn phím) gồm 2 tab dạng Segmented Pill ở đỉnh:

#### Tab 1: **Ghép nối nhanh** (mặc định)
- **Trước khi mở cửa**:
  - Giải thích ngắn gọn 3 bước: *Mở cửa tạm 3 phút → Kết nối máy mới vào Wi-Fi → Bấm Duyệt & Khoá lại*.
  - Lưu ý nhỏ: khuyên tắt *"Địa chỉ Wi-Fi riêng tư"* (hoặc chọn *"Cố định"*) trên điện thoại mới để tránh đổi MAC về sau.
  - Nút chính: **`Mở cửa ghép nối (3 phút)`** (màu `AppColors.good` / `AppColors.accent`).
- **Trong khi đang mở cửa**:
  - Thanh trạng thái nổi bật hiển thị đồng hồ đếm ngược **`02:58`** (`tabularFigures`) + thanh tiến độ thời gian còn lại + `CircularProgressIndicator` nhỏ đang lắng nghe thiết bị mới mỗi 3 giây.
  - Danh sách thiết bị mới vừa kết nối vào Wi-Fi: mỗi dòng có tên máy, IP, MAC, cảnh báo nhỏ nếu là MAC ngẫu nhiên, và nút **`+ Duyệt`** (chuyển thành dấu `✓ Đã duyệt` màu xanh sau khi thêm).
  - Nút hành động dưới cùng: **`Hoàn tất & Khoá lại Whitelist`** (luôn gọi `closePairingWindow()`).
  - **Quản lý vòng đời chặt chẽ**:
    - Hủy toàn bộ `Timer` (đếm ngược 1s & poll 3s) trong `dispose()`.
    - Khi đồng hồ về `00:00`, tự động gọi `closePairingWindow()` và báo `✓ Đã tự động khoá lại Whitelist`.
    - Dùng `PopScope` / xác nhận khi người dùng vuốt đóng sheet lúc cửa vẫn đang mở (hỏi **Khoá lại Whitelist** hoặc **Để mở tiếp** với banner hiển thị trên `DevicesScreen`).

#### Tab 2: **Nhập MAC thủ công**
- Ô nhập **Địa chỉ MAC** (`fontFeatures: [tabularFigures()]`, `textCapitalization: characters`) kèm nút icon **Dán từ Clipboard** (`Clipboard.getData`) và nút xoá nhanh.
- Hiển thị ngay dòng preview MAC đã chuẩn hoá (`AA:BB:CC:11:22:33`) hoặc lỗi định dạng rõ ràng.
- Nếu phát hiện bit LAA (MAC ngẫu nhiên) → hiện cảnh báo nhẹ màu vàng ngay dưới ô nhập.
- Ô nhập **Tên gợi nhớ** (tuỳ chọn).
- Nút chính **`Thêm vào Whitelist`** (không cần mở cửa Wi-Fi).

### 2.4. `mobile-app/lib/ui/screens/devices_screen.dart`
- Trên **Header Strip** (khi đang ở chế độ **Whitelist**):
  - Bổ sung micro-pill **`+ Thêm`** nổi bật màu xanh lá (`AppColors.good.withValues(alpha: 0.16)`, viền `0.75dp`) ngay cạnh nút `Dọn` và `⋯` để mở `AddWhitelistDeviceSheet`.
- Trong menu **`⋯`**: cũng bổ sung mục **`Thêm thiết bị mới vào Whitelist`** khi ở chế độ Whitelist.
- Nếu phát hiện phiên mở cửa tạm đang chạy nền hoặc bị quên chưa khoá (từ `pairing_expires_at_ms` + `!_diag.wifiFilterEnabled`), hiển thị **Banner Cảnh báo đỏ/cam** ngay dưới Header Strip kèm nút **`Khoá lại Whitelist`** 1 chạm.

### 2.5. Kiểm thử (`mobile-app/test/widget_test.dart`)
- Bổ sung unit test cho `DeviceBlockService.parseAndFormatMac`:
  - Chuẩn hoá đúng `aa:bb:cc:11:22:33`, `AA-BB-CC-11-22-33`, `aabbcc112233`, `aa.bb.cc.11.22.33` → `AA:BB:CC:11:22:33`.
  - Trả về `null` với chuỗi sai độ dài hoặc ký tự không phải hex.
- Bổ sung unit test cho `DeviceActivityStore` lưu/xoá `pairingExpiresAt`.

---

## 3. Ràng buộc an toàn & Hiệu năng

- **Tuyệt đối không rò rỉ Timer**: Hủy cả timer đếm ngược và timer polling trong `dispose()` của `AddWhitelistDeviceSheet`.
- **An toàn mạng Wi-Fi**: Tự động khoá lại Whitelist khi hết 3 phút và có cơ chế phát hiện mở cửa quên khoá khi mở lại app.
- **Không làm rỗng danh sách Whitelist**: Luôn xác minh `enable=0&model=1` giữ nguyên danh sách Whitelist trên router thật trước khi chốt code Mobile.

---

## 4. Kế hoạch kiểm chứng sau khi triển khai

1. `python -m py_compile web-app/router_client.py web-app/server.py` → PASS.
2. Kiểm chứng API `set_wifi_macfilter?enable=0&model=1` và `edit_device?mac=...&model=1&option=0` trực tiếp trên router AX3000 thật.
3. `flutter analyze --no-fatal-infos` → 0 lỗi, 0 cảnh báo.
4. `flutter test` → toàn bộ unit & widget test PASS.
