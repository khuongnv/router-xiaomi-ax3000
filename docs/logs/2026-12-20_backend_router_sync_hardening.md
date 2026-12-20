# 📋 Nhật Ký Thực Thi: Khắc phục mất đồng bộ DB ↔ Router Xiaomi AX3000 (5 lớp phòng thủ)

- **Ngày thực hiện**: 2026-12-20 19:07:38
- **Agent phụ trách**: `lead-architect`
- **Yêu cầu gốc**: Rà soát nguyên nhân hay xảy ra mất đồng bộ dữ liệu giữa Backend và Router Xiaomi dù chỉ duy nhất Backend tác động, và triển khai giải pháp khắc phục toàn diện.
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Phân Tích & Kế Hoạch (Analysis & Planning)
- **Tài liệu kế hoạch**:
  - `docs/plans/PLAN_20261220_01_ROUTER_WEB.md`
  - `docs/plans/PLAN_20261220_01_FLUTTER_UI.md`
- **6 nguyên nhân gốc được xác định**:
  1. Thiếu khóa toàn cục (Race Condition) giữa `sync_from_router()` và các thao tác ghi (`manage_device`, `set_access_policy`, `delete_device`, `reconcile`, `pairing`, `PUT /api/v1/wifi`) làm snapshot cũ ghi đè DB và gây xung đột UCI trên Xiaomi AX3000.
  2. Không kiểm tra `code == 0` khi đọc Router (`devicelist`, `wifi_macfilter_info`) kết hợp tranh chấp `stok` 401 khiến lỗi thoáng qua xóa trắng `router_whitelisted = 0` toàn bộ DB.
  3. `_revoke_router_access` fallback nhầm sang `model=0` (Blacklist) khi API lỗi; `enforce_expired_access` và `delete_device` không kiểm tra kết quả trả về từ Router.
  4. Bắn chồng 2–3 lệnh `edit_device` không giãn nhịp (bao gồm gỡ Blacklist thừa), không Read-After-Write Verify và không xử lý Ambiguous Timeout khi `hostapd` reload.
  5. Trạng thái Pairing Mode chỉ nằm trong RAM, mất khi restart và nuốt lỗi khi hết giờ.
  6. Mobile gọi `POST /api/v1/devices/sync` định kỳ mỗi 30s chồng lên Poller 15s của Backend; UI chưa tách lỗi mất kết nối Router khỏi sai lệch dữ liệu.

## 2. Chi Tiết Các Bước Thực Hiện (Execution Steps)
- **Bước 1 (Lớp 1 — Router Gate & Serialized Client)**: Tuần tự hóa toàn bộ HTTP & refresh `stok` bằng `threading.RLock()` trong `RouterClient`, bổ sung `call_checked()`, dùng khóa chung `_router_lock` cho mọi thao tác Router (kể cả `wifi.py`), thêm coalescing 3s cho `/sync`, và hủy chu kỳ sync khi đọc lỗi mà không làm hỏng cache SQLite.
- **Bước 2 (Lớp 2 — Verified Write)**: Viết `_apply_whitelist_membership()` với pacing 250ms, Read-After-Write Verification + 1 lần retry, Ambiguous Timeout Recovery, bỏ lệnh Blacklist thừa, và sửa triệt để `_revoke_router_access`, `enforce_expired_access`, `delete_device`.
- **Bước 3 (Lớp 3 — Crash-Safe Pairing)**: Lưu `pairing_state_v1` vào SQLite `app_state`, xác minh khóa lại Whitelist trước khi hạ cờ, retry tự động qua Poller và `recover_pairing_on_startup()` khi Backend khởi động lại.
- **Bước 4 (Lớp 4 — DB Sync State & Safe Auto-Reconcile)**: Migration thêm `sync_status`, `sync_error`, `last_policy_updated_at`, `drift_streak`; triển khai `_auto_reconcile_if_needed()` với anti-flap 2 chu kỳ, Write Cooldown 5s, cooldown 60s, bảo vệ không làm rỗng Whitelist và Circuit Breaker >50%.
- **Bước 5 (Lớp 5 — Frontend & Mobile)**: Tách rõ trạng thái `Router tạm bận` (`router_reachable == false`) với sai lệch dữ liệu, đổi auto-refresh trên Mobile sang `GET ?source=db`, thêm nhãn `auto_reconcile` và `startup_recovery`.

## 3. Danh Sách Tệp Thay Đổi (Impacted Files)
- `[Created]` `docs/plans/PLAN_20261220_01_ROUTER_WEB.md`
- `[Created]` `docs/plans/PLAN_20261220_01_FLUTTER_UI.md`
- `[Created]` `docs/processes/PROCESS_20261220_01_ROUTER_WEB.md`
- `[Created]` `docs/processes/PROCESS_20261220_01_FLUTTER_UI.md`
- `[Modified]` `backend/app/config.py`
- `[Modified]` `backend/app/db/database.py`
- `[Modified]` `backend/app/db/repositories.py`
- `[Modified]` `backend/app/services/router_client.py`
- `[Modified]` `backend/app/services/device_service.py`
- `[Modified]` `backend/app/services/poller.py`
- `[Modified]` `backend/app/routers/devices.py`
- `[Modified]` `backend/app/routers/wifi.py`
- `[Modified]` `backend/app/main.py`
- `[Modified]` `backend/tests/test_backend.py`
- `[Modified]` `frontend/src/types.ts`
- `[Modified]` `frontend/src/utils/formatters.ts`
- `[Modified]` `frontend/src/pages/DevicesPage.tsx`
- `[Modified]` `mobile/lib/data/models/device_models.dart`
- `[Modified]` `mobile/lib/core/utils/formatters.dart`
- `[Modified]` `mobile/lib/ui/screens/devices_screen.dart`
- `[Modified]` `mobile/test/widget_test.dart`

## 4. Kiểm Thử & Xác Minh (Verification & Testing)
- Backend `py_compile`: **PASS** (0 lỗi).
- Backend `pytest -v`: **11/11 PASSED** (bao gồm 6 test mới mô phỏng đủ 6 nguyên nhân gốc).
- Frontend `npm run build`: **PASS** (0 lỗi TypeScript/Vite).
- Mobile `flutter test --no-pub`: **6/6 PASSED**.
- Mobile `dart analyze`: **PASS** (0 lỗi).

## 5. Kết Luận & Hướng Dẫn Tiếp Theo (Conclusion & Next Steps)
- Toàn bộ 5 lớp phòng thủ đã hoàn tất và vượt qua mọi bài kiểm thử tự động.
- Bước tiếp theo: Triển khai bản cập nhật Backend + Frontend lên Mac M1 Pro (`backend/deploy/deploy_mac.py`), chạy `/build` hoặc `/git-sync` khi sẵn sàng đẩy code / phát hành bản Mobile mới.
