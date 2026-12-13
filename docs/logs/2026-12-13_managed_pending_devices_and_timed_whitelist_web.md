# 📋 Nhật Ký Thực Thi: Cơ chế quản lý thiết bị (Đang quản lý / Hàng chờ), Rescan và Whitelist hẹn giờ đếm ngược trên Web

- **Ngày thực hiện**: 2026-12-13 23:40:00
- **Agent phụ trách**: `lead-architect`
- **Yêu cầu gốc**: Thay đổi cơ chế quản lý mặc định theo style Whitelist hướng quản lý thiết bị: phân tách danh sách **Đang quản lý** và **Hàng chờ** (MAC mới quét vào hàng chờ, cho phép thêm quản lý hoặc xóa), bổ sung nút **Rescan**, **đổi tên & ghi chú**, và **Whitelist có thời hạn đếm ngược (VD 2 tiếng về 0 tự động chặn 24/7)** — thực hiện trên Frontend trước.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Thay Đổi Kiến Trúc & Tính Năng
- **SQLite Migration an toàn (`backend/app/db/database.py`, `repositories.py`)**:
  - Tự động bổ sung các cột `management_status` (`managed | pending | deleted`), `managed_at`, `access_expires_at`, `notes` trên DB hiện hữu mà không mất dữ liệu.
  - Bootstrap 1 lần duy nhất (`managed_bootstrap_v1`): tự động chuyển các thiết bị đang nằm trong Whitelist của router sang `managed`, các MAC còn lại và MAC mới phát hiện tự động vào `pending`.
- **Backend API & Auto-Expire 24/7 (`backend/app/services/device_service.py`, `routers/devices.py`)**:
  - `POST /api/v1/devices/rescan`: Quét lại Router tức thì và đưa MAC mới vào Hàng chờ.
  - `POST /api/v1/devices/{mac}/manage`: Duyệt thiết bị từ Hàng chờ sang Đang quản lý (kèm tên, ghi chú, chọn chế độ Vĩnh viễn / Hẹn giờ / Chặn sẵn).
  - `POST /api/v1/devices/{mac}/access`: Thay đổi quyền truy cập trên thiết bị Đang quản lý (`permanent`, `timed` + `duration_minutes` + `extend`, hoặc `blocked`).
  - `DELETE /api/v1/devices/{mac}` & `POST /api/v1/devices/restore-deleted`: Xóa thiết bị khỏi Hàng chờ hoặc Đang quản lý (tự gỡ khỏi Whitelist nếu đang bật) và hỗ trợ khôi phục về Hàng chờ.
  - **Tự động chặn khi hết giờ 24/7**: Hàm `enforce_expired_access()` chạy tự động trên mỗi chu kỳ Poller 15 giây của Mac M1 Pro và trước mỗi lượt tải snapshot, tự gỡ MAC khỏi Whitelist khi đồng hồ đếm về 0 và ghi nhận sự kiện `timed_access_expired` vào SQLite.
- **Frontend React Liquid Glass (`frontend/src/pages/DevicesPage.tsx`, `types.ts`, `formatters.ts`, `liquid-glass.css`)**:
  - Mặc định hiển thị theo mô hình Whitelist với 2 tab chính: **Đang quản lý** (kèm bộ lọc con: Tất cả / Đang online / Đang hẹn giờ / Đang chặn) và **Hàng chờ** (badge cam nổi bật khi có thiết bị chờ duyệt).
  - Nút **Rescan Router** ở đầu trang, nút **Mở ghép nối 5p**, nút **Thêm MAC thủ công**.
  - **Đồng hồ đếm ngược thời gian thực (`⏳ Còn HH:MM:SS`)** nhảy từng giây ngay trên thẻ thiết bị, kèm modal chọn nhanh **30 phút / 1 tiếng / 2 tiếng / 4 tiếng / tùy chỉnh phút**, hỗ trợ **Cộng thêm thời gian (Gia hạn)** hoặc chuyển về **Vĩnh viễn**.
  - Đổi tên & ghi chú quản lý trực tiếp, xem lịch sử sự kiện 24/7, xóa & khôi phục thiết bị đã xóa.

## 2. Kiểm Thử & Triển Khai Thực Tế
- `pytest -v` (`backend/tests/test_backend.py`): **4/4 passed** (bao gồm test Rescan, Pending -> Managed, hẹn giờ 2 tiếng + gia hạn 30 phút, tự động chặn khi quá hạn và ghi lịch sử `timed_access_expired`, xóa & khôi phục).
- `npm run build` (`frontend/`): **0 errors** (`dist/assets/index-C8f9p2y_.js`).
- Triển khai thực tế lên **Mac M1 Pro (`http://100.111.29.5:8088`)** qua `deploy_mac.py`:
  - Xác minh live `POST /api/v1/devices/rescan`: `RESCAN_OK: True`, tổng **43 thiết bị** đã tự phân loại chuẩn thành **8 Đang quản lý** (các thiết bị đang trong Whitelist) và **35 Hàng chờ**.
  - Giao diện Web mới phục vụ trực tiếp tại `http://100.111.29.5:8088`.
