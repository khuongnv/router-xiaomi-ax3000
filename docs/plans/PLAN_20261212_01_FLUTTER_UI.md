# 📋 PLAN: Đồng Bộ Chặn Thiết Bị Toàn Diện & Chẩn Đoán Lên Flutter Mobile App

- **Mã kế hoạch**: `PLAN_20261212_01_FLUTTER_UI`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `mobile-app/lib/data/router/`, `mobile-app/lib/ui/screens/devices_screen.dart`, `mobile-app/test/widget_test.dart`
- **Điều kiện tiên quyết**: Hoàn tất xác minh payload thực tế của firmware Xiaomi AX3000 ở `PLAN_20261212_01_ROUTER_WEB`.
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Mục Tiêu Kiến Trúc & UX (Liquid Glass x Apple Music HIG)

Đưa toàn bộ cơ chế chẩn đoán và chặn thiết bị 2 tầng (Wi-Fi Blacklist + WAN Firewall) đã xác minh ở Web Lab lên ứng dụng Flutter (Android & iOS), đảm bảo:
- Tách logic xử lý dữ liệu chặn khỏi `DevicesScreen` sang tầng Data (`DeviceBlockService`) để dễ kiểm thử bằng unit test và giữ màn hình gọn sạch.
- Người dùng biết **chính xác** thiết bị đang bị chặn ở tầng nào (`Chặn Wi-Fi`, `Chặn WAN`, hay cả hai) và **tại sao** một thiết bị có thể vẫn vào được mạng (AP Mode, IPv6, MAC ngẫu nhiên LAA, bộ lọc Wi-Fi đang tắt).
- Tuân thủ chuẩn Liquid Glass (`#000000`, `GlassCard` viền `0.75dp`, không dùng `BackdropFilter` trong `ListView.builder`).

---

## 2. Chi Tiết Thay Đổi Từng Tầng

### 2.1. Tầng Data: `mobile-app/lib/data/router/device_block_service.dart` `[Create]`
Xây dựng model bất biến và service điều phối:
- **Models**:
  - `RouterBlockDiagnostics`:
    - `bool isApMode` (từ `misystem/newstatus` -> `netmode != 0`)
    - `bool ipv6Enabled` (từ `xqnetwork/get_ipv6`)
    - `bool wifiFilterEnabled` (từ `xqnetwork/wifi_macfilter_info`)
    - `int wifiFilterMode` (`0 = Blacklist`, `1 = Whitelist`)
  - `DeviceItem`:
    - `String mac` (đã chuẩn hóa `UPPERCASE`)
    - `String name`, `List<String> ips`, `bool online`, `bool isLan`
    - `String? wifiBand` (`2.4G` / `5G`), `int? signal`
    - `bool wanBlocked` (`authority.wan == 0`)
    - `bool wifiBlocked` (có trong Wi-Fi Blacklist khi đang bật Blacklist)
    - `bool isRandomizedMac` (kiểm tra bit LAA trên octet đầu)
    - `bool get isBlocked => wanBlocked || wifiBlocked;`
  - `enum BlockMode { full, wanOnly }`
- **Helper thuần (dễ viết unit test)**:
  - `normalizeMac(String raw)` -> viết hoa, trim khoảng trắng.
  - `isLocallyAdministeredMac(String mac)` -> trả `true` khi `(firstByte & 0x02) != 0` và không phải multicast (`(firstByte & 0x01) == 0`).
  - `mergeDevices(...)` -> gộp chuẩn xác `devicelist`, `wifi_macfilter_info`, `wifi_connect_devices` theo `normalizeMac`.
- **Hành động**:
  - `loadSnapshot()`: gọi song song các API read-only (có `catchError` an toàn cho từng endpoint phụ như `get_ipv6` nếu firmware không hỗ trợ).
  - `blockDevice(DeviceItem device, BlockMode mode)`:
    - Nếu `BlockMode.full`: gọi chặn WAN (`xqsystem/set_mac_filter`, `wan=0`) **và** thêm vào Wi-Fi Blacklist (kích hoạt Blacklist nếu đang tắt; **từ chối tự đổi nếu router đang dùng chế độ Whitelist** và trả thông báo rõ ràng).
    - Nếu `BlockMode.wanOnly`: chỉ gọi `xqsystem/set_mac_filter` (`wan=0`).
  - `unblockDevice(DeviceItem device)` & `unblockAll(List<DeviceItem> blocked)`:
    - Gỡ đồng bộ cả WAN (`wan=1`) và Wi-Fi Blacklist (nếu thiết bị có mặt trong blacklist).

### 2.2. Tầng UI: `mobile-app/lib/ui/screens/devices_screen.dart` `[Modify]`
- Thay thế các lời gọi `widget.api.call(...)` rải rác bằng `DeviceBlockService(widget.api)`.
- **Banner chẩn đoán thông minh** (dùng `GlassCard` viền màu `AppColors.warn`, chỉ hiển thị khi có ít nhất 1 cảnh báo thực sự):
  - `Router đang ở AP Mode`: nhắc dùng chế độ **Chặn Wi-Fi** (vì chặn WAN không có tác dụng).
  - `IPv6 đang bật`: cảnh báo chặn WAN đơn thuần có thể bị lọt qua IPv6, khuyến nghị **Chặn toàn diện (Wi-Fi + WAN)**.
  - `Bộ lọc Wi-Fi đang ở chế độ Whitelist`: thông báo không tự ghi đè sang Blacklist.
- **Badge trên mỗi thẻ thiết bị**:
  - Hiển thị rõ loại chặn: `Chặn Wi-Fi + WAN` / `Chỉ chặn WAN` / `Chặn Wi-Fi`.
  - Nếu `device.isRandomizedMac`: hiển thị tag nhỏ màu hổ phách `MAC ngẫu nhiên` (chạm vào hiện giải thích ngắn: *"Thiết bị dùng Private Wi-Fi Address có thể đổi MAC để vào lại mạng; nên tắt trên thiết bị hoặc dùng Whitelist"*).
  - Nếu `device.isBlocked && device.online`: hiển thị cảnh báo nhỏ `Vẫn đang kết nối Wi-Fi` kèm gợi ý chuyển sang **Chặn toàn diện** nếu mới chỉ chặn WAN.
- **Bottom Sheet / Dialog chọn kiểu chặn** khi bấm **Chặn**:
  - Lựa chọn 1 *(mặc định / khuyến nghị cho thiết bị Wi-Fi)*: **Chặn toàn diện (Ngắt Wi-Fi + Chặn Internet)** — đá khỏi sóng Wi-Fi ngay lập tức, chặn cả IPv4 & IPv6.
  - Lựa chọn 2: **Chỉ chặn Internet (WAN)** — giữ kết nối LAN nội bộ (phù hợp thiết bị cắm dây LAN / máy in / camera nội bộ).

### 2.3. Kiểm thử Unit Test: `mobile-app/test/widget_test.dart` `[Modify]`
Bổ sung nhóm test cho `DeviceBlockService`:
- `normalizeMac`: chuẩn hóa chữ thường/hoa và khoảng trắng.
- `isLocallyAdministeredMac`: nhận diện đúng MAC ngẫu nhiên (`02:...`, `DA:...`, `76:...`) vs MAC phần cứng thật (`00:...`, `DC:...`, `B8:...`).
- `mergeDevices`: ghép đúng trạng thái `wanBlocked`, `wifiBlocked`, xử lý trường hợp `wifiFilterEnabled == false` hoặc MAC khác chữ hoa/thường.

---

## 3. Danh Sách Tệp Dự Kiến Tác Động (Mobile App)

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `mobile-app/lib/data/router/device_block_service.dart` | `[Create]` | Service & models chẩn đoán + chặn/bỏ chặn đồng bộ 2 tầng (Wi-Fi Blacklist + WAN) |
| `mobile-app/lib/ui/screens/devices_screen.dart` | `[Modify]` | Banner chẩn đoán, badge trạng thái chặn & MAC LAA, hộp thoại chọn kiểu chặn |
| `mobile-app/test/widget_test.dart` | `[Modify]` | Unit test cho chuẩn hóa MAC, nhận diện LAA, và logic merge trạng thái chặn |

---

## 4. Tiêu Chí Nghiệm Thu (Acceptance Criteria)
- Không phát sinh warning/error khi chạy `flutter analyze --no-fatal-infos`.
- Toàn bộ unit test cũ + mới trong `flutter test` pass 100%.
- Trên thiết bị thật kết nối Xiaomi AX3000:
  - Khi bấm **Chặn toàn diện**, thiết bị Wi-Fi bị ngắt kết nối ngay lập tức và không truy cập được cả IPv4 lẫn IPv6.
  - Khi bấm **Bỏ chặn**, thiết bị được gỡ khỏi cả WAN filter lẫn Wi-Fi Blacklist và kết nối lại bình thường.
  - Nếu thiết bị dùng MAC ngẫu nhiên hoặc router đang bật IPv6/AP Mode, giao diện hiển thị rõ cảnh báo để người dùng hiểu nguyên nhân thay vì thấy "Đang chặn" mà không rõ vì sao vẫn vào được mạng.
