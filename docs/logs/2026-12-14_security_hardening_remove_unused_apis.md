# 📋 Nhật Ký Thực Thi: Gỡ bỏ đổi mật khẩu quản trị và xóa toàn bộ API dư thừa không dùng cho Mobile App

- **Ngày thực hiện**: 2026-12-14 10:21:40
- **Agent phụ trách**: `lead-architect`
- **Yêu cầu gốc**: Bỏ tính năng đổi mật khẩu quản trị, rà soát và loại bỏ toàn bộ API Backend không dùng cho Mobile App nhằm thu hẹp tối đa bề mặt tấn công khi mở HTTPS công khai.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Kết Quả Rà Soát & Các API Đã Gỡ Bỏ (Attack Surface Hardening)
- **Tắt hoàn toàn tài liệu API công khai**: `docs_url=None`, `redoc_url=None`, `openapi_url=None` (chặn `/api/docs`, `/openapi.json`, `/docs` → trả về `404`).
- **Tối giản `/api/v1/health`**: Chỉ trả `{"status": "ok"}`, không tiết lộ IP LAN router (`192.168.31.1`), phiên bản hay trạng thái poller nội bộ.
- **Xóa toàn bộ nhóm `/api/v1/system/*`** (`backend/app/routers/system.py`):
  - `ANY /api/v1/system/proxy/{module}/{action}` (proxy LuCI tùy ý — rủi ro lớn nhất).
  - `POST /api/v1/system/reboot` (khởi động lại router từ xa).
  - `POST /api/v1/system/rename`, `GET /api/v1/system`.
- **Xóa toàn bộ nhóm `/api/v1/dashboard`** (`backend/app/routers/dashboard.py`).
- **Thu gọn nhóm `/api/v1/auth/*`**:
  - Gỡ bỏ `POST /api/v1/auth/change-password` và `GET /api/v1/auth/me`.
  - Chỉ giữ lại đúng 3 API: `POST /login`, `POST /refresh`, `POST /logout`.
- **Thu gọn nhóm `/api/v1/devices/*`**:
  - Gỡ bỏ 6 API cũ không còn dùng: `GET /events`, `POST /unblock-all`, `POST /clean-offline`, `POST /restore-hidden`, `POST /{mac}/block`, `POST /{mac}/whitelist`.
- **Làm sạch `/api/v1/wifi`**: Loại bỏ trường `raw` thừa từ router khi trả về `GET /api/v1/wifi`.
- **Chặn catch-all `/api/{rest:path}`**: Mọi đường dẫn `/api/*` không tồn tại trên mọi HTTP method đều trả chuẩn `404 Not Found`.
- **Gỡ bỏ UI đổi mật khẩu quản trị** trên cả Mobile App (`mobile/lib/ui/screens/wifi_screen.dart`, `backend_api.dart`) và Web Frontend (`frontend/src/App.tsx`), xóa 2 trang legacy thừa (`DashboardPage.tsx`, `SystemPage.tsx`).

## 2. Danh Sách Tệp Thay Đổi
- `[Deleted]` `backend/app/routers/system.py`, `backend/app/routers/dashboard.py`, `frontend/src/pages/DashboardPage.tsx`, `frontend/src/pages/SystemPage.tsx`
- `[Modified]` `backend/app/main.py`, `backend/app/routers/auth.py`, `backend/app/routers/devices.py`, `backend/app/routers/wifi.py`, `backend/app/schemas/models.py`, `backend/tests/test_backend.py`
- `[Modified]` `mobile/lib/data/api/backend_api.dart`, `mobile/lib/ui/screens/wifi_screen.dart`, `frontend/src/App.tsx`

## 3. Kiểm Thử & Triển Khai Thực Tế (Mac M1 Pro)
- `pytest backend/tests -v`: **5/5 pass** (bao gồm bộ kiểm thử xác nhận 14 đường dẫn bị gỡ bỏ trả `404`).
- `flutter test` (`mobile/`): **6/6 pass**.
- `npm run build` (`frontend/`): **Thành công (2.00s)**.
- Đã deploy trực tiếp lên Mac M1 Pro (`launchd`) và xác minh live trên `https://khuongnv-m1pro.tail658f00.ts.net`: toàn bộ endpoint bị xóa đều trả **`404`**, `/api/v1/health` chỉ trả `{"status":"ok"}`, đăng nhập và `/api/v1/devices?source=db` hoạt động ổn định.
