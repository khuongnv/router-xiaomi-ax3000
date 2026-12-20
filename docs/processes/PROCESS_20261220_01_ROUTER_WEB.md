# PROCESS 20261220-01 — BACKEND & ROUTER XIAOMI: Khắc phục mất đồng bộ dữ liệu DB ↔ Router (5 lớp phòng thủ)

- **Ngày thực thi**: 2026-12-20
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261220_01_ROUTER_WEB.md`
- **Phụ trách**: `lead-architect`, `router-api-specialist`, `web-lab-specialist`, `qa-release-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã triển khai

### Lớp 1: Global Router Gate & Serialized `RouterClient`
- **`backend/app/services/router_client.py`**:
  - Đổi khóa sang `threading.RLock()` bao bọc toàn bộ `call_raw()` (kiểm tra `stok`, HTTP I/O, xử lý 401/re-login) → chấm dứt tranh chấp refresh `stok` giữa nhiều luồng.
  - Bổ sung retry 1 lần cho lỗi kết nối/HTTP 5xx thoáng qua trên GET idempotent.
  - Bổ sung `call_checked()` và thuộc tính `code`, `endpoint`, `transient` trên `RouterError` để từ chối mọi phản hồi `code != 0` hoặc `non-json`.
- **`backend/app/services/device_service.py` & `backend/app/routers/wifi.py` & `backend/app/routers/devices.py`**:
  - Áp dụng khóa toàn cục `self._router_lock = threading.RLock()` (kèm `router_exclusive()`) cho toàn bộ thao tác đọc/ghi Router (`sync_from_router`, `enforce_expired_access`, `manage_device`, `set_access_policy`, `delete_device`, `reconcile_discrepancies`, `start_pairing`, `stop_pairing`, `switch_filter_mode`, `rename_device`, `block_device`, `set_whitelist`, `pairing_candidates`, `GET/PUT /api/v1/wifi`).
  - Thêm coalescing (`sync_min_interval_seconds = 3.0`) cho `POST /api/v1/devices/sync` (hỗ trợ `?force=true` và `/rescan`).
  - Trong `sync_from_router()`: dùng `call_checked()` cho `misystem/devicelist`, `xqnetwork/wifi_macfilter_info`, `xqnetwork/wifi_macfilter_info?model=1`; khi lỗi **tuyệt đối không ghi đè SQLite**, chỉ cập nhật `router_reachable = False`, `last_sync_error`, `consecutive_sync_errors`.

### Lớp 2: Verified Write & Sửa lỗi thu hồi/hết giờ/xóa
- **`backend/app/services/device_service.py`**:
  - Bổ sung `_apply_whitelist_membership()` với pacing (`write_pacing_seconds = 0.25`), **Read-After-Write Verification** (đọc lại `wifi_macfilter_info?model=1` + tự retry 1 lần nếu UCI bỏ sót), và **Ambiguous Timeout Recovery** (tự đọc lại Router khi gặp timeout/reset kết nối lúc `hostapd` reload).
  - Loại bỏ lệnh `edit_device(model=0, option=1)` thừa khi thiết bị không nằm trong Blacklist (`router_blocked == 0`).
  - Sửa `_revoke_router_access()`: dùng `call_checked()`, không bao giờ fallback chuyển Router sang Blacklist (`model=0`) khi lỗi đọc.
  - Sửa `enforce_expired_access()`: chỉ cập nhật DB `desired_allowed = 0` khi lệnh gỡ trên Router đã verify thành công; nếu lỗi hoặc là MAC cuối cùng thì giữ nguyên trạng thái và gắn `sync_status = 'push_failed'` để tự thử lại ở chu kỳ sau.
  - Sửa `delete_device()`: kiểm tra chặt `wifi_macfilter_info?model=1` qua `_read_whitelist_macs_checked()`.

### Lớp 3: Crash-Safe Pairing Mode & Startup Recovery
- **`backend/app/services/device_service.py`, `backend/app/services/poller.py`, `backend/app/main.py`**:
  - Lưu trạng thái Pairing vào SQLite `app_state` (`pairing_state_v1`).
  - `start_pairing()` ghi trạng thái trước khi mở bộ lọc (rollback nếu gọi Router lỗi); `stop_pairing()` xác minh Router đã khóa `enable=1, model=1` trước khi hạ cờ, nếu lỗi giữ `restore_pending=True` để `BackgroundPoller` tự thử lại mỗi 15s.
  - `main.py` gọi `recover_pairing_on_startup()` khi khởi động và chỉ hủy timer trong RAM (`cancel_pairing_timer()`) khi shutdown.

### Lớp 4: SQLite Sync State, Anti-Flap & Safe Auto-Reconcile
- **`backend/app/config.py`, `backend/app/db/database.py`, `backend/app/db/repositories.py`, `backend/app/services/device_service.py`**:
  - Migration idempotent thêm cột `sync_status`, `sync_error`, `last_policy_updated_at`, `drift_streak` trên bảng `devices`, và lưu `desired_filter_mode_v1` trong `app_state`.
  - Bổ sung `_auto_reconcile_if_needed()` với anti-flap (`auto_reconcile_min_streak = 2`, `write_sync_grace_seconds = 5.0`), cooldown (`60s`), bảo vệ không làm rỗng Whitelist, chỉ tự gỡ `deleted` (giữ `pending` cho Admin duyệt), và **Circuit Breaker** ngắt mạch khi >50% thiết bị quản lý lệch cùng lúc.

### Lớp 5: Frontend Web Admin (`frontend/`)
- **`frontend/src/types.ts`, `frontend/src/utils/formatters.ts`, `frontend/src/pages/DevicesPage.tsx`**:
  - Hiển thị tách biệt badge vàng `Router tạm bận • Dùng DB` khi `router_reachable === false` so với cảnh báo lệch dữ liệu.
  - Bổ sung nhãn tiếng Việt cho `auto_reconcile` và `startup_recovery`.
  - Giãn nhịp đồng bộ khi đồng hồ đếm ngược chạm `0` để giảm gọi `/sync` đồng loạt.

---

## 2. Kết quả kiểm chứng

- `python -m py_compile` toàn bộ `backend/app/**/*.py`: **PASS** (0 lỗi).
- `pytest -v` (`backend/tests/test_backend.py`): **11/11 PASSED** (bao gồm 6 bộ test mới cho race condition, lỗi 401/500 không xóa trắng DB, không chuyển nhầm Blacklist khi revoke/expire lỗi, read-after-write + ambiguous timeout recovery, crash-safe pairing startup recovery, và safe auto-reconcile + circuit breaker).
- `npm run build` (`frontend/`): **PASS** (0 lỗi TypeScript/Vite, `dist/assets/index-B6758-dw.js` built trong 3.58s).
