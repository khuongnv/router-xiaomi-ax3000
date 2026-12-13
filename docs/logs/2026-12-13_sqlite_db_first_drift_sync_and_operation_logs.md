# 📋 Nhật Ký Thực Thi: Kiến trúc SQLite DB-First, phát hiện sai lệch đồng bộ Router và bảng Lịch sử thao tác

- **Ngày thực hiện**: 2026-12-13 23:51:00
- **Agent phụ trách**: `lead-architect`
- **Yêu cầu gốc**: Khi load hệ thống ưu tiên đọc tối đa từ SQLite DB, sau đó mới đồng bộ với Router; có sai lệch mới thông báo và cho phép cập nhật. Trước mắt đẩy toàn bộ thiết bị đang cho phép trên Router vào danh sách Đang quản lý, tổ chức DB lưu danh sách và lịch sử thao tác riêng biệt.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Tổ Chức Cơ Sở Dữ Liệu SQLite (`backend/app/db/database.py`, `repositories.py`)
- **Bảng `devices` (Nguồn dữ liệu quản lý chính + cache Router):**
  - *Trạng thái mong muốn (DB Source of Truth):* `management_status` (`managed | pending | deleted`), `managed_at`, `desired_allowed` (`0/1`), `access_expires_at`, `custom_name`, `notes`.
  - *Trạng thái thực tế lần đồng bộ cuối từ Router:* `router_whitelisted`, `router_blocked`, `router_wan_blocked`, `is_online`, `is_lan`, `last_ip`, `wifi_band`, `last_signal`, `session_seconds`, `first_seen_at`, `last_seen_at`, `total_online_seconds`.
- **Bảng `operation_logs` (Bảng lịch sử thao tác riêng biệt):**
  - Lưu có cấu trúc toàn bộ thao tác quản trị & tự động 24/7: `id`, `action`, `target_mac`, `target_name`, `actor`, `summary`, `detail_json`, `status`, `created_at`.
- **Bảng `device_events`:** Lưu riêng dòng thời gian kết nối Online/Offline 24/7 của từng thiết bị.
- **Bảng `app_state`:** Lưu cache trạng thái Router (`router_diagnostics_cache_v2`) và cờ bootstrap `db_first_bootstrap_v2`.

## 2. Cơ Chế DB-First, Phát Hiện Sai Lệch & Đồng Bộ 2 Chiều
- `GET /api/v1/devices?source=db` (mặc định): Đọc **100% từ SQLite**, không gọi Router — tốc độ phản hồi thực tế qua Tailscale chỉ **~68 ms** (nhanh hơn >200 lần so với gọi trực tiếp Router).
- `POST /api/v1/devices/sync` & Poller 24/7 (15s/lần): Đối soát ngầm với Router, cập nhật cache, tự động chặn thiết bị hết giờ và tính toán danh sách sai lệch `discrepancies`:
  - `missing_on_router`: DB đang Cho phép nhưng Router chưa có trong Whitelist.
  - `unexpected_on_router`: DB đang Chặn nhưng Router vẫn đang cho phép.
  - `unmanaged_whitelisted`: Thiết bị chưa nằm ở Đang quản lý nhưng đang có trong Whitelist của Router.
  - `filter_mode_mismatch`: Router đang tắt bộ lọc hoặc ở chế độ Blacklist.
- `POST /api/v1/devices/reconcile`: Xử lý sai lệch 1 chạm theo cả 2 hướng (`push_db_to_router` — đẩy cấu hình DB xuống Router, hoặc `pull_router_to_db` — cập nhật DB theo Router), hỗ trợ cả toàn bộ lẫn từng MAC lẻ.
- `GET /api/v1/devices/operations`: Truy vấn toàn bộ nhật ký thao tác quản trị có lọc theo MAC / loại thao tác.

## 3. Nâng Cấp Frontend (`frontend/src/pages/DevicesPage.tsx`, `DeviceHistoryDrawer.tsx`)
- Mở trang đọc ngay từ SQLite (`SQLite DB-First`), sau đó đối soát ngầm với Router (`Đang đối soát Router...` → `Khớp Router`).
- Chỉ hiển thị **Banner cảnh báo sai lệch DB ↔ Router** khi thực sự có lệch, kèm nút **Đẩy DB → Router** và **Cập nhật DB ← Router** cho cả danh sách và từng thiết bị.
- Bổ sung Tab thứ 3 **Lịch sử thao tác** (bảng nhật ký `operation_logs` có tìm kiếm) và tách 2 tab *Thao tác* / *Online-Offline* trong Drawer chi tiết từng thiết bị.

## 4. Kết Quả Kiểm Thử & Xác Minh Thực Tế Trên Mac M1 Pro
- `pytest -v`: **5/5 passed** (xác minh 0 lời gọi Router khi đọc `GET /api/v1/devices`, phát hiện đúng 2 sai lệch, reconcile 2 chiều về `0` sai lệch, ghi đủ `operation_logs`).
- `npm run build` (`frontend/`): **0 lỗi**.
- Xác minh live tại `http://100.111.29.5:8088`:
  - `GET /api/v1/devices?source=db`: **68.1 ms**, `source=sqlite`, **7 Đang quản lý** (tự động đẩy toàn bộ 7 thiết bị đang cho phép trên Router vào Đang quản lý), **35 Hàng chờ**, **0 sai lệch**.
  - `GET /api/v1/devices/operations`: đã ghi nhận `Khởi tạo DB: đưa 7 thiết bị đang cho phép trên Router vào Đang quản lý`.
