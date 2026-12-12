# 📋 Nhật Ký Thực Thi: Chuẩn hoá Tab Thiết bị (4 cột cố định + Rescan) & Đồng bộ Liquid Glass WiFi/Hệ thống

- **Ngày thực thi**: 2026-12-12
- **Agent chủ trì**: `flutter-ui-specialist` (phối hợp `web-lab-specialist`, `qa-release-specialist`)
- **Kế hoạch liên quan**:
  - `docs/plans/PLAN_20261212_07_FLUTTER_UI.md`
  - `docs/plans/PLAN_20261212_07_ROUTER_WEB.md`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Tóm Tắt Thay Đổi

1. **Tab Thiết bị (`devices_screen.dart`, `device_activity_store.dart`, `web-app/static/index.html`)**:
   - Lưu cache chế độ lọc gần nhất (mặc định **Whitelist**), cố định **4 cột bộ lọc** (`Tất cả`, `Online`, `Cho phép`, `Chưa phép`) cho cả Whitelist lẫn Blacklist để loại bỏ hoàn toàn hiện tượng giật đổi bố cục khi tải dữ liệu.
   - Bổ sung nút **`Rescan`** trực tiếp trong tab **`Chưa phép`** (cả đầu danh sách, trạng thái trống và menu `⋯`) để xoá danh sách ẩn cục bộ và quét khôi phục toàn bộ list theo router.
2. **Tab WiFi (`wifi_screen.dart`)**:
   - Đồng bộ Header Strip trạng thái Band Steering & băng tần; thay `Switch` Material → `CupertinoSwitch`, `DropdownButton` công suất → Segmented Pill 3 mức (`Thấp · Vừa · Mạnh`), `Checkbox` Ẩn SSID → hàng `CupertinoSwitch` chuẩn iOS, thu gọn các ô input mảnh.
3. **Tab Hệ thống (`system_screen.dart`)**:
   - Gom `Model + Firmware` thành 1 Hero Router Card và `WAN + LAN + DHCP` thành 1 Grouped Glass Card gọn gàng; thêm App Icon vào thẻ `Ứng dụng & Cập nhật`; tinh chỉnh nút `Khởi động lại router` sang kính đỏ mờ chuẩn AMOLED.

---

## 2. Kết Quả Kiểm Chứng

- `python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py`: **PASS**
- `flutter analyze --no-fatal-infos`: **PASS** (0 lỗi, 0 cảnh báo)
- `flutter test`: **PASS** (`13/13` test thành công)
- Nhật ký thực thi:
  - `docs/processes/PROCESS_20261212_07_FLUTTER_UI.md`
  - `docs/processes/PROCESS_20261212_07_ROUTER_WEB.md`
