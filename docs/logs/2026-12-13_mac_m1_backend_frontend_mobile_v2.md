# 📋 Nhật Ký Thực Thi: Xây dựng Backend 24/7, Frontend React và Mobile Flutter quản lý thiết bị Wi-Fi

- **Ngày thực hiện**: 2026-12-13 23:05:41
- **Agent phụ trách**: `lead-architect`
- **Yêu cầu gốc**: Xây dựng Backend và Frontend chạy 24/7 trên máy Mac M1 Pro (`100.111.29.5`) trong mạng LAN qua Tailscale VPN, kèm Mobile App Flutter mới siêu gọn chỉ quản lý thiết bị kết nối Wi-Fi.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Phân Tích & Kế Hoạch (Analysis & Planning)
- **Bối cảnh & Mục tiêu kỹ thuật**:
  - Chuyển kiến trúc từ kết nối LAN trực tiếp sang mô hình máy chủ trung tâm 24/7 trên Mac M1 Pro (`100.111.29.5`) đặt trong LAN cùng Router Xiaomi AX3000 (`192.168.31.1`) và truy cập từ xa an toàn qua Tailscale VPN.
  - Giữ nguyên `web-app/` và `mobile-app/` cũ làm bản tham chiếu; phát triển hệ thống mới trong `backend/`, `frontend/` (đổi tên từ `frontenđ/`), và `mobile/`.
  - Bảo mật truy cập bằng Username/Password JWT đầy đủ (Access + Refresh Token rotation, lưu trong `flutter_secure_storage` trên Mobile).
  - Theo dõi lịch sử online/offline & `last_seen_at` 24/7 vào SQLite WAL mode bằng Background Poller trên Mac M1 Pro.
- **Phạm vi ảnh hưởng**: `backend/`, `frontend/`, `mobile/`, `.gitignore`, `docs/logs/`.

## 2. Chi Tiết Các Bước Thực Hiện (Execution Steps)
- **Phase 0**: Đổi tên `frontenđ/` -> `frontend/`, cập nhật `.gitignore`, khởi tạo tệp nhật ký.
- **Phase 1 (`backend/`)**:
  - Xây dựng FastAPI + SQLite WAL (`users`, `refresh_tokens`, `devices`, `device_events`), PBKDF2-SHA256 + JWT HS256 (`auth_service.py`).
  - Kế thừa giao thức LuCI AX3000 (`router_client.py`) và chuẩn hóa nghiệp vụ thiết bị (`device_service.py`: chặn 2 tầng, Blacklist <-> Whitelist an toàn 3 bước, Pairing Mode tự khóa ở phía Server, MAC ngẫu nhiên LAA, dọn/khôi phục thiết bị offline).
  - Bổ sung Background Poller 24/7 (`poller.py`) tự đồng bộ mỗi 15 giây và ghi sự kiện vào SQLite.
  - Tạo kịch bản triển khai macOS `launchd` (`deploy/com.khuongnv.mirouter.plist`, `deploy/setup_mac.sh`, `deploy/deploy_mac.py`).
- **Phase 2 (`frontend/`)**:
  - Xây dựng React + Vite + TypeScript chuẩn **Liquid Glass x Apple Music HIG** (AMOLED `#000000`, Mi Orange `#FF6900`).
  - Đầy đủ 5 màn hình: Login, Dashboard realtime, Thiết bị + Drawer lịch sử 24/7, Cấu hình Wi-Fi 2.4G/5G, Hệ thống & LuCI API Console.
  - Build tĩnh `frontend/dist/` được FastAPI phục vụ chung 1 cổng (`8088`).
- **Phase 3 (`mobile/` — Mi Wi-Fi Guard)**:
  - Khởi tạo ứng dụng Flutter mới (`com.khuongnv.mi_wifi_guard`) siêu gọn, chỉ tập trung quản lý thiết bị kết nối Wi-Fi (2 tab: Thiết bị & Cài đặt).
  - Kết nối về Backend trên Mac M1 Pro (`http://100.111.29.5:8088`) bằng JWT + tự động refresh token.
  - Hỗ trợ xem lịch sử 24/7 từ SQLite, chặn/bỏ chặn, Whitelist/Blacklist, Pairing 5 phút & thêm MAC thủ công.
- **Phase 4 (Triển khai thực tế lên Mac M1 Pro)**:
  - Đẩy gói `backend/` + `frontend/dist/` lên `khuongnv@100.111.29.5:~/services/mi-router-ax3000`, cài venv Python, nạp dịch vụ `launchd` (`com.khuongnv.mirouter`) chạy 24/7.
  - Khắc phục Python 3.9 trên macOS bằng `eval-type-backport` và xử lý độ trễ `launchctl bootout` trong `setup_mac.sh`.

## 3. Danh Sách Tệp Thay Đổi (Impacted Files)
- `[Modified]` `.gitignore` — Bỏ qua `backend/.env`, `backend/data/`, `backend/.venv/`, `frontend/node_modules/`, `frontend/dist/`, `mobile/build/`.
- `[Created]` `backend/app/**`, `backend/deploy/**`, `backend/tests/test_backend.py`, `backend/requirements.txt`, `backend/.env.example`, `backend/README.md`.
- `[Created]` `frontend/src/**`, `frontend/package.json`, `frontend/vite.config.ts`, `frontend/tsconfig.json`, `frontend/index.html`.
- `[Created]` `mobile/lib/**`, `mobile/test/widget_test.dart`, `mobile/pubspec.yaml`, cấu hình Android/iOS cleartext/local networking.

## 4. Kiểm Thử & Xác Minh (Verification & Testing)
- Backend Python syntax & unit/API tests: `pytest -v` -> **3/3 passed**.
- Frontend React production build: `npm run build` (`tsc -b && vite build`) -> **0 errors** (`dist/` ~60 KB gzip).
- Single-Origin SPA serving: FastAPI phục vụ `/` và `/devices` -> **200 OK**.
- Mobile Flutter tests & release build: `flutter test` -> **4/4 passed**, `flutter build apk --release --split-per-abi` -> **thành công** (`app-arm64-v8a-release.apk` 17.2 MB, `app-armeabi-v7a-release.apk` 14.9 MB).
- Kiểm thử thực tế trên **Mac M1 Pro (`http://100.111.29.5:8088`) qua Tailscale**:
  - `GET /api/v1/health`: `status=ok`, `router_configured=true`, `poller.running=true`, `poll_count >= 1`, `last_error=null`.
  - `POST /api/v1/auth/login` + `GET /api/v1/devices`: đồng bộ thành công **43 thiết bị (6 online, chế độ Whitelist đang bật)** từ Router AX3000 thật.
  - `GET /`: phục vụ giao diện Web React Liquid Glass thành công (`200 OK`).

## 5. Kết Luận & Hướng Dẫn Tiếp Theo (Conclusion & Next Steps)
- Hệ thống Backend + Frontend đã chạy ổn định 24/7 trên Mac M1 Pro tại `http://100.111.29.5:8088`.
- Người dùng nên đổi mật khẩu tài khoản quản trị mặc định ngay sau lần đăng nhập đầu tiên trên giao diện Web (tab **Hệ thống**) hoặc trên Mobile App (tab **Cài đặt**).
