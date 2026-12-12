# PLAN 20261212-06 — WEB LAB: Đồng bộ chuyển Blacklist ↔ Whitelist sang tab Hệ thống

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `web-app/` (`static/index.html`)
- **Phụ trách**: `web-lab-specialist`, `lead-architect`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Mục tiêu

Giữ đồng bộ kiến trúc thông tin (Information Architecture) giữa **Web Lab (`web-app/`)** và **Mobile App (`mobile-app/`)**:
- Di chuyển khối điều khiển chuyển đổi chế độ **`Blacklist ↔ Whitelist`** từ tab **Thiết bị (`#dev`)** sang tab **Hệ thống (`#sys`)** để tránh thao tác nhầm khi quản lý thiết bị hằng ngày.
- Trên tab **Thiết bị (`#dev`)**, thay thế khối chuyển đổi bằng một nhãn trạng thái chế độ gọn (chỉ đọc) kèm đường dẫn nhỏ `Đổi trong Hệ thống →` gọi `go('sys')`.

---

## 2. Chi tiết thay đổi

### 2.1. `web-app/static/index.html`
1. **Tab Hệ thống (`#sys` / `loadSys()`)**:
   - Nạp thêm `xqnetwork/wifi_macfilter_info` (và `misystem/devicelist` khi cần chuyển sang Whitelist) trong `loadSys()`.
   - Render thẻ `Chế độ lọc Wi-Fi (MAC Filter)` ngay trong `#sysGrid` chứa cặp nút segmented `Blacklist` / `Whitelist` (gọi lại `switchFilterMode(0|1)` sẵn có), giữ nguyên luồng an toàn tự thêm toàn bộ máy đang online vào Whitelist trước khi bật.
   - Sau khi chuyển chế độ thành công trong tab Hệ thống, cập nhật lại `loadSys()` để phản ánh tức thời.
2. **Tab Thiết bị (`#dev` / `renderDev()`)**:
   - Thay `#devModeBar` từ thanh chuyển đổi 2 nút lớn thành một **badge trạng thái nhỏ gọn** (VD: `● Whitelist · 7 thiết bị` hoặc `● Blacklist · 1 đang chặn`) kèm nút phụ nhỏ `Đổi chế độ →` nhảy sang `go('sys')`.
   - Loại bỏ emoji thừa trên các nút bộ lọc `#devTabs` để đồng nhất phong cách tinh gọn với Mobile App.
   - Đảm bảo mọi giá trị động hiển thị qua `esc(...)` để chống XSS tuyệt đối.

---

## 3. Kế hoạch kiểm chứng

1. `python -m py_compile web-app/server.py web-app/router_client.py` → PASS.
2. Kiểm tra trên Web Lab local (`http://127.0.0.1:8088`):
   - Tab **Thiết bị** chỉ hiển thị badge trạng thái chế độ + link sang Hệ thống, không còn nút bấm nhầm Blacklist/Whitelist.
   - Tab **Hệ thống** hiển thị card **Chế độ lọc Wi-Fi** và chuyển đổi hoạt động bình thường.
