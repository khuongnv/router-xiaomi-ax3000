# 📋 PLAN: Bổ Sung Hiển Thị Thời Gian Cuối Sử Dụng Mạng — Router API & Web Lab

- **Mã kế hoạch**: `PLAN_20261212_02_ROUTER_WEB`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html`, `web-app/tools/diagnose_block.py` (tùy chọn bổ sung đọc trường thời gian)
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Phân Tích Dữ Liệu Thời Gian Từ Router Xiaomi AX3000

Qua khảo sát giao thức LuCI của **Xiaomi AX3000 (RA80)**:
- `misystem/devicelist` trả về cho mỗi thiết bị:
  - `online`: `1` (đang kết nối) / `0` (offline).
  - `ip[]`: mỗi phần tử có `ip`, `active` (`1`/`0`), `online` (số giây kết nối liên tục trong phiên hiện tại/gần nhất, ví dụ `"35033"`), `downspeed`, `upspeed`.
  - `statistics`: có thể chứa `online` (giây), `downspeed`, `upspeed`, `download`, `upload`.
  - Một số firmware/bản mở rộng có thể có trường timestamp tuyệt đối (`last_online`, `lastOnline`, `last_seen`, `utime`), nhưng **đa số stock MiWiFi AX3000 không lưu ngày/giờ ngắt kết nối tuyệt đối cho thiết bị offline lâu**.
- `misystem/status` (`dev[]`):
  - Trả về `mac`, `online` (số giây online trong phiên), `downspeed`, `upspeed`.

### Chiến lược xác định "Thời gian cuối sử dụng mạng" chính xác & trung thực (2 nguồn)
1. **Nguồn trực tiếp từ Router**:
   - Đọc `sessionSec` = thời lượng phiên (giây) từ `ip[]` (ưu tiên phần tử `active == 1`, fallback sang `max(ip[].online)` hoặc `statistics.online` / `status.dev[].online`).
   - Đọc timestamp tuyệt đối nếu firmware có trả về (`last_online` / `lastOnline` / `last_seen` / `utime` > `1_000_000_000`).
2. **Nguồn ghi nhận cục bộ bền vững theo MAC (`localStorage`)**:
   - Khóa lưu: `mirouter_last_seen_v1` (dạng JSON map `{ "AA:BB:CC:...": epochMs }`, giới hạn tối đa 500 MAC cũ nhất tự dọn).
   - Mỗi lần `loadDash()` hoặc `loadDev()` tải dữ liệu: với mọi thiết bị đang `online == 1` (hoặc có trong `misystem/status` `dev[]`), tự động cập nhật `lastSeen[mac] = Date.now()`.
3. **Quy tắc hiển thị tiếng Việt trực quan**:
   - **Đang Online (`online == 1`)**: `Đang dùng` + thời lượng phiên (VD: `Đang dùng · 2h 15m`).
   - **Offline + có `lastSeenAt`**:
     - `< 1 phút`: `Vừa dùng xong`
     - `< 60 phút`: `15 phút trước (11:39)`
     - Hôm nay: `Hôm nay, 09:42`
     - Hôm qua: `Hôm qua, 22:15`
     - Cũ hơn: `10/12 20:30`
     - *(Nếu có `sessionSec > 0`, hiển thị thêm phụ chú `· phiên cuối 45m`).*
   - **Offline + chưa có `lastSeenAt`** (thiết bị đã ngắt từ trước lần mở web đầu tiên):
     - Nếu có `sessionSec > 0`: `Phiên gần nhất 1h 20m`
     - Nếu không có dữ liệu: `Chưa ghi nhận` *(không bịa giờ giả)*.

---

## 2. Chi Tiết Thay Đổi Trên Web Lab (`web-app/static/index.html`)

1. **Bộ hàm helper thời gian**:
   - `loadLastSeenMap()` / `saveLastSeenMap()` / `recordOnlineMacs(macs)`: quản lý `localStorage` an toàn (`try/catch` khi trình duyệt chặn storage).
   - `extractSessionSec(dev, statusMap)`: lấy số giây phiên từ `ip[]`, `statistics`, `status.dev[]`.
   - `extractRouterLastSeenMs(dev)`: lấy timestamp tuyệt đối nếu router có trả về (tự nhận diện giây vs mili-giây).
   - `formatLastSeen(ms)`: định dạng tiếng Việt ngắn gọn (`Vừa dùng xong`, `X phút trước (HH:mm)`, `Hôm nay, HH:mm`, `Hôm qua, HH:mm`, `dd/MM HH:mm`).
2. **Cập nhật `loadDash()` & `loadDev()`**:
   - Trong `loadDash()`: cập nhật `recordOnlineMacs` cho toàn bộ MAC trong `s.dev` (để ngay cả khi người dùng chỉ mở tab Tổng quan, thời điểm sử dụng cuối của các thiết bị vẫn được ghi nhận liên tục mỗi 3 giây!).
   - Trong `loadDev()`: gọi bổ sung `misystem/status` (có fallback `{}` nếu lỗi) để bổ sung `online` giây nếu `devicelist` thiếu; ghi nhận `lastSeen` cho mọi thiết bị `online == 1`; gắn `lastSeenMs` và `sessionSec` vào từng phần tử `devAll`.
3. **Cập nhật bảng thiết bị (`renderDev()`)**:
   - Bổ sung cột **Dùng gần nhất** vào bảng `#devTbl` (tăng `colspan` từ `5` lên `6` cho dòng bulk unblock và trạng thái trống).
   - Sắp xếp danh sách mặc định: **Đang online trước** -> **Offline có `lastSeenMs` gần nhất trước** -> **Chưa ghi nhận xuống dưới**.

---

## 3. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `web-app/static/index.html` | `[Modify]` | Thêm helper lưu/định dạng `lastSeen`, cập nhật từ `loadDash`/`loadDev`, thêm cột **Dùng gần nhất** & sắp xếp ưu tiên trên bảng thiết bị |

---

## 4. Kiểm Chứng
- Kiểm tra cú pháp & smoke-test `web-app/server.py` trả về HTML mới có cột `Dùng gần nhất` và helper `formatLastSeen`.
- Xác minh hiển thị đúng với cả 3 trạng thái: Đang dùng, Offline có `lastSeen`, Offline chưa ghi nhận.
