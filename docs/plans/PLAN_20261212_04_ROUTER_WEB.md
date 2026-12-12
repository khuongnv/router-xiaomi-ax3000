# 📋 PLAN: Bổ Sung Nút Dọn Thiết Bị Offline (Clean) — Web Lab

- **Mã kế hoạch**: `PLAN_20261212_04_ROUTER_WEB`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html`
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Bối Cảnh & Mục Tiêu

- Qua kiểm tra thực tế trên router `RA80 / fw 1.0.46`, `xqnetwork/wifi_macfilter_info.flist` giữ tới ~40 bản ghi thiết bị từng kết nối trong quá khứ (phần lớn là MAC ngẫu nhiên cũ), trong khi firmware gốc không cung cấp API LuCI xóa từng bản ghi trong `flist`.
- Bổ sung nút **🧹 Clean (Dọn offline)** ngay trên giao diện Web Lab giúp quản lý danh sách thiết bị gọn sạch tức thì mà không phải khởi động lại router.

---

## 2. Quy Tắc An Toàn & Hành Vi Clean Thông Minh

1. **Đối tượng được dọn (`isCleanable(dev)`)**:
   - Thiết bị thỏa đồng thời:
     - `online === false` (đang offline).
     - `whitelisted === false` (không nằm trong danh sách Whitelist).
     - `wifiBlocked === false && wanBlocked === false` (không nằm trong danh sách Blacklist / chặn).
   - **Tuyệt đối KHÔNG bao giờ ẩn** thiết bị đang online, đang được cấp quyền Whitelist, hoặc đang nằm trong danh sách chặn!
2. **Lưu trữ bền vững (`localStorage`)**:
   - Khóa lưu: `mirouter_hidden_macs_v1` (mảng JSON các MAC chữ hoa đã dọn).
   - Khi dọn: đồng thời xóa các MAC đó khỏi `mirouter_last_seen_v1` để bộ nhớ trình duyệt luôn gọn.
3. **Tự động hiện lại khi kết nối lại (Auto-Unhide)**:
   - Mỗi lần `loadDev()` tải dữ liệu: nếu một MAC đang nằm trong `mirouter_hidden_macs_v1` nhưng router báo **`online == 1`** (hoặc có mặt trong `macfilter` Whitelist/Blacklist), tự động xóa MAC đó khỏi danh sách ẩn và lưu lại để không bao giờ bỏ sót thiết bị hoạt động!
4. **Khôi phục linh hoạt**:
   - Nếu đang có thiết bị ẩn (`hiddenCount > 0`), hiển thị nút phụ gọn **`Hiện lại (N đã dọn)`** để người dùng xem lại toàn bộ lịch sử bất cứ lúc nào.

---

## 3. Chi Tiết Thay Đổi Trên `web-app/static/index.html`

1. **Helper lưu trữ**:
   - `HIDDEN_KEY = 'mirouter_hidden_macs_v1'`
   - `loadHiddenMacs()`, `saveHiddenMacs(set)`, `cleanOfflineDevices()`, `restoreHiddenDevices()`.
2. **Tích hợp trong `loadDev()`**:
   - Auto-unhide các MAC đang `online` hoặc thuộc `wfMacs`.
   - Lọc bỏ các MAC còn trong tập ẩn khỏi `devAll` và lưu số lượng `devHiddenCount` (chỉ đếm các MAC thực sự đang tồn tại trong dữ liệu router).
3. **Nút Clean trên UI (`renderDev()`)**:
   - Đặt nút **`🧹 Clean (N)`** ngay cạnh nút làm mới `↻` trên thanh công cụ tab Thiết bị (chỉ hiện khi có `cleanableCount > 0`) **và** ở đầu bảng khi đang xem tab `Chưa phép` (nếu có thiết bị offline dọn được).
   - Đặt nút nhỏ **`Hiện lại (M)`** khi `devHiddenCount > 0`.
   - Có hộp thoại `confirm()` trước khi dọn: *"Dọn gọn N thiết bị đã offline (không thuộc Whitelist/Blacklist)? Thiết bị sẽ tự hiện lại nếu kết nối lại Wi-Fi."*

---

## 4. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `web-app/static/index.html` | `[Modify]` | Thêm helper lưu `hidden_macs`, auto-unhide khi online, nút `🧹 Clean` và nút `Hiện lại` trên tab Thiết bị |
