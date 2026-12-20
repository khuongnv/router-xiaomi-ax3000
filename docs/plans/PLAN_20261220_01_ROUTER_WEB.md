# PLAN 20261220-01 — BACKEND & ROUTER XIAOMI: Rà soát nguyên nhân mất đồng bộ dữ liệu DB ↔ Router & Thiết kế kiến trúc đồng bộ bền vững

- **Ngày lập**: 2026-12-20
- **Phân hệ**: `backend/` (`router_client.py`, `device_service.py`, `poller.py`, `database.py`, `repositories.py`, `config.py`, `main.py`, `routers/wifi.py`, `routers/devices.py`, `tests/test_backend.py`) và `frontend/` (`DevicesPage.tsx`, `types.ts`)
- **Phụ trách**: `lead-architect`, `router-api-specialist`, `web-lab-specialist`, `qa-release-specialist`
- **Trạng thái**: ✅ Đã triển khai (xem `docs/processes/PROCESS_20261220_01_ROUTER_WEB.md`)

---

## 1. Bối Cảnh & Vấn Đề Thực Tế

Mặc dù **chỉ có duy nhất Backend** (chạy 24/7 trên Mac M1 Pro) tác động vào Router Xiaomi AX3000 (`RA80`), hệ thống vẫn thường xuyên phát sinh cảnh báo **mất đồng bộ dữ liệu (Discrepancy / Drift)** giữa SQLite DB và Router (`missing_on_router`, `unexpected_on_router`, `unmanaged_whitelisted`, `filter_mode_mismatch`).

Qua rà soát toàn bộ mã nguồn `backend/app/`, nguyên nhân **không đến từ tác nhân bên ngoài**, mà đến từ **6 lỗ hổng đồng bộ, tranh chấp luồng (concurrency) và đặc thù giao thức LuCI/UCI trên Xiaomi AX3000** ngay trong chính Backend và cách Client gọi `/sync`.

---

## 2. Phân Tích Chi Tiết 6 Nguyên Nhân Gốc Rễ

### Nguyên nhân #1 (Nghiêm trọng nhất — Xảy ra thường xuyên nhất): Race Condition giữa Poller/Sync và các thao tác ghi — Thiếu Router Mutex toàn cục
- **Vị trí mã nguồn**:
  - `backend/app/services/device_service.py`: `sync_from_router()` (dòng 451) khóa bằng `self._sync_lock`, nhưng **toàn bộ các hàm ghi** đều **KHÔNG** giữ `_sync_lock`: `manage_device()` (dòng 740), `set_access_policy()` (dòng 920), `delete_device()` (dòng 1044), `reconcile_discrepancies()` (dòng 631), `start_pairing()` (dòng 1335), `stop_pairing()` (dòng 1373), `switch_filter_mode()` (dòng 1196), `rename_device()` (dòng 1277).
  - `backend/app/routers/wifi.py`: `PUT /api/v1/wifi` gọi `xqnetwork/set_wifi` (làm Router reload `hostapd` 5–15 giây) hoàn toàn độc lập, không có khóa chung với `DeviceService`.
- **Cơ chế gây lệch (Stale Snapshot Overwrite)**:
  1. `T=0.0s`: `BackgroundPoller` (15s/lần) hoặc `POST /api/v1/devices/sync` (từ Web/Mobile) chạy `sync_from_router()`, gọi `fetch_raw_router_state()` gồm **5 HTTP request tuần tự** mất 1–4 giây. Request #2 (`wifi_macfilter_info`) chụp trạng thái cũ lúc MAC `X` chưa nằm trong Whitelist (`r_wl = 0`).
  2. `T=0.8s`: Admin bấm **Cấp phép** (hoặc **Chặn**) thiết bị `X`. Hàm `set_access_policy()` chạy song song không bị chặn bởi lock → đẩy thành công lên Router và ghi SQLite `desired_allowed = 1, router_whitelisted = 1`.
  3. `T=2.5s`: `sync_from_router()` hoàn thành 5 HTTP calls và gọi `repo.sync_poll_snapshot(observed)` bằng dữ liệu chụp từ `T=0.0s` → **ghi đè `router_whitelisted = 0`** trong SQLite!
  4. Ngay lập tức `_compute_discrepancies()` báo sai lệch **`missing_on_router`** (hoặc **`unexpected_on_router`** khi chặn), dù trên Router thực tế đã khớp!
- **Tác động phụ trên Xiaomi AX3000**: Firmware LuCI/UCI của RA80 không thread-safe; nhiều request `edit_device` / `set_wifi_macfilter` song song dễ bị ghi đè config `/etc/config/macfilter` (last-writer-wins).

---

### Nguyên nhân #2 (Nghiêm trọng — Gây báo lệch hàng loạt toàn bộ thiết bị): Không kiểm tra `code == 0` khi đọc Router & Hiệu ứng dây chuyền mất `stok`
- **Vị trí mã nguồn**:
  - `backend/app/services/router_client.py` (dòng 106–151): `call_raw()` chỉ khóa quanh `_ensure_token()` và `_invalidate()`, **không khóa trong lúc gọi HTTP + retry**. Khi nhiều luồng cùng gặp HTTP `401` (hết hạn `stok`), Thread A đăng nhập lấy `stok_1`, Thread B đăng nhập lấy `stok_2` làm vô hiệu hóa `stok_1` trên Xiaomi LuCI → lần retry của Thread A nhận `401` lần 2 (`retry=False`) và **KHÔNG raise exception** mà trả về `{"code": 401, ...}`! Tương tự khi Router trả HTTP `500/502/503` hoặc HTML non-JSON lúc reload Wi-Fi.
  - `backend/app/services/device_service.py` (`sync_from_router`, dòng 458–470): **không kiểm tra `dl.get("code") == 0`, `wf.get("code") == 0`, hay `wl_info.get("code") == 0`**. Thậm chí nhánh `else` dùng `_safe_call()` nuốt sạch exception trả về `{"code": -1}`.
  - `backend/app/db/repositories.py` (`sync_poll_snapshot`, dòng 314–327): mọi thiết bị không có trong `observed_macs` đều bị ép `router_whitelisted = 0`.
- **Cơ chế gây lệch**:
  - Chỉ cần 1 lần Router bận/reload Wi-Fi/token 401 khi Poller chạy:
    - `wf.get("enable", 0)` thành `False`, `wf.get("model", 0)` thành `0`, `wf_macs` và `wl_macs` thành `set()`.
    - Backend vẫn ghi đè `ROUTER_DIAG_KEY` thành `is_whitelist_mode = False` và cập nhật **toàn bộ thiết bị trong SQLite** thành `router_whitelisted = 0`!
  - Kết quả: Đồng loạt bật cảnh báo **`filter_mode_mismatch`** và **`missing_on_router`** cho toàn bộ danh sách thiết bị đang quản lý.

---

### Nguyên nhân #3 (Nghiêm trọng — Lỗi logic trực tiếp ép sai trạng thái): Thiếu kiểm tra `code == 0` và nhánh Fallback chuyển nhầm sang Blacklist trong các hàm Thu hồi/Hết giờ/Xóa
- **Vị trí mã nguồn**:
  1. `_revoke_router_access()` (`device_service.py:883-918`):
     - Không kiểm tra `wf.get("code") == 0`. Khi `wf` lỗi (thiếu key `model` và `enable`), `wf_model` mặc định về `0` (Blacklist) và `wf_enable` thành `False` → Backend **tự động bắn lệnh `set_wifi_macfilter?enable=1&model=0` ép Router chuyển từ Whitelist sang Blacklist**, đồng thời không gỡ MAC khỏi Whitelist (`model=1`)!
  2. `enforce_expired_access()` (`device_service.py:167-210`):
     - Không kiểm tra `code == 0` của `wf`, `wl_info`, và đặc biệt **bỏ qua hoàn toàn kết quả trả về của `edit_device(model=1, option=1)`** (dòng 184)! Nếu Router lỗi/từ chối, DB vẫn ghi `desired_allowed=0, access_expires_at=None, router_whitelisted=0` → lệch vĩnh viễn `unexpected_on_router`.
     - Nếu thiết bị hết giờ là **thiết bị duy nhất trong Whitelist (`len(wl_macs) == 1`)**: nhánh `if mac in wl_macs and len(wl_macs) > 1` bị bỏ qua (Router không gỡ), nhưng dòng 198 vẫn ghi `desired_allowed=0, router_whitelisted=1` → chắc chắn tạo ra sai lệch vĩnh viễn.
  3. `delete_device()` (`device_service.py:1054-1071`):
     - Không kiểm tra `wl_info.get("code") == 0`. Nếu gọi `wifi_macfilter_info` lỗi, `wl_macs` rỗng → bỏ qua gỡ MAC trên Router nhưng vẫn đánh dấu `management_status='deleted'` trong DB → lần poll sau báo **`unmanaged_whitelisted`**.

---

### Nguyên nhân #4 (Cao — Đặc thù Xiaomi AX3000 RA80): Bắn chồng nhiều lệnh `edit_device`, ghi DB lạc quan không xác minh lại (Read-After-Write), và Timeout mập mờ
- **Vị trí mã nguồn**:
  - `manage_device()` (dòng 760–785, 822–845) & `set_access_policy()` (dòng 947–965, 995–1012): mỗi lần cấp phép bắn liền **2–3 lệnh `edit_device` không giãn nhịp**:
    1. `edit_device?mac=M&model=1&option=0` (thêm Whitelist)
    2. `edit_device?mac=M&model=0&option=1` (**vô điều kiện**, kể cả khi Router đang ở Whitelist và MAC không hề nằm trong Blacklist; không kiểm tra kết quả)
    3. `POST edit_device(mac=M, name=...)` (ngay sau 2 lệnh trên)
  - `reconcile_discrepancies()` (dòng 654–686): chạy vòng `for` bắn hàng loạt `edit_device` với `0ms` delay.
- **Cơ chế gây lệch**:
  - Mỗi lệnh `edit_device` trên Xiaomi AX3000 kích hoạt `uci commit` và reload `hostapd`/wireless bất đồng bộ. Bắn 2–3 lệnh liên tiếp trong vài chục mili-giây gây tranh chấp UCI (lệnh trước mất hiệu lực hoặc không commit xuống config), dù LuCI vẫn trả `code: 0`.
  - Backend ghi lạc quan `router_whitelisted = True/False` mà **không đọc lại `wifi_macfilter_info?model=1` để xác minh**.
  - **Timeout mập mờ (Ambiguous Timeout)**: Khi `edit_device` khiến Wi-Fi/uhttpd trên Router giật nhẹ gây `ReadTimeout` / `ConnectionResetError`, thực tế **Router ĐÃ áp dụng lệnh**, nhưng Backend ném `HTTP 502` và **không cập nhật DB** → 15 giây sau Poller quét thấy Router đã đổi khác DB → báo lệch!

---

### Nguyên nhân #5 (Trung bình–Cao): Trạng thái Pairing Mode chỉ lưu trên RAM và có khe hở đóng/mở
- **Vị trí mã nguồn**: `device_service.py` (dòng 1335–1400), `main.py` (dòng 81).
- **Cơ chế gây lệch**:
  1. `_pairing_active`, `_pairing_expires_at`, `_pairing_timer` chỉ nằm trong RAM. Khi Backend restart (`launchd`/deploy/crash), `main.py:81` gọi `stop_pairing(restore_whitelist=False)` → Router bị bỏ quên ở trạng thái `enable=0` (tắt Whitelist) vĩnh viễn → lệch `filter_mode_mismatch`.
  2. `start_pairing()` gọi Router tắt Whitelist (`enable=0`) **TRƯỚC** khi set `_pairing_active = True`; `stop_pairing()` set `_pairing_active = False` **TRƯỚC** khi gọi Router bật lại Whitelist (`enable=1`). Poller xen vào khe hở này sẽ chụp `enable=0` và ghi lỗi lệch.
  3. `_auto_close_pairing()` dùng `except Exception: pass` và `stop_pairing()` không kiểm tra `res.get("code") == 0` → nếu hết 5 phút đúng lúc Router bận, lệnh bật lại Whitelist thất bại âm thầm, không retry!

---

### Nguyên nhân #6 (Kiến trúc & Client): Bão gọi `POST /sync` từ Client + Thiếu phân tách lỗi mạng vs lệch thật + Chưa có Self-Healing có kiểm soát
- **Client tạo áp lực thừa lên Router**: Ngoài `BackgroundPoller` (15s/lần), `mobile/` còn có `_autoSyncTimer` gọi `POST /api/v1/devices/sync` mỗi 30s, và cả Web lẫn Mobile đều bắn `POST /sync` đồng loạt khi đồng hồ đếm ngược chạm `0` — tăng xác suất đụng độ với thao tác Admin và làm quá tải LuCI AX3000.
- **Không phân biệt "Đang chờ đẩy / Router tạm bận" với "Sai lệch thật"**: Mọi lỗi đọc/ghi thoáng qua hoặc độ trễ commit 1–2 giây của `hostapd` đều lập tức trở thành cảnh báo đỏ bắt Admin bấm Reconcile thủ công.
- **Chưa có cơ chế tự động chữa lệch (Auto-Reconcile) an toàn**: Dù DB là nguồn chân lý duy nhất (Single Source of Truth) và chỉ Backend thao tác Router, hệ thống hiện chưa có hàng đợi retry (`sync_status`) và bộ tự động đối soát/đẩy lại có rào chắn an toàn.

---

## 3. Giải Pháp Kiến Trúc Tổng Thể (5 Lớp Phòng Thủ)

```mermaid
flowchart LR
    API["Admin Mutations / Wi-Fi / Pairing / Poller"] --> Gate["Lớp 1: Global Router Gate (RLock) + Single-Flight Sync"]
    Gate --> RC["RouterClient (Serialized HTTP + Token Refresh + call_checked)"]
    RC --> Router["Xiaomi AX3000 (RA80)"]
    Router --> Verify["Lớp 2: Verified Write (Pacing + Read-After-Write + Ambiguous Timeout Recovery)"]
    Verify --> DB["SQLite DB-First (devices + sync_status + pairing_state_v1)"]
    DB --> Reconciler["Lớp 4: Safe Auto-Reconciler (2-Cycle Debounce + Safety Guards + Audit Log)"]
    Reconciler --> Gate
```

### Lớp 1: Chuẩn Hóa Giao Tiếp Router & Khóa Toàn Cục (Eliminate Race Conditions & Silent Failures)
1. **`backend/app/services/router_client.py`**:
   - Bổ sung `self._io_lock = threading.RLock()` bao bọc toàn bộ `call_raw()` (gồm kiểm tra `stok`, HTTP I/O, xử lý `401` và re-login) để **không bao giờ có 2 thread cùng bắn request hoặc tranh nhau refresh `stok` trên cùng 1 Router AX3000**.
   - Bổ sung phương thức `call_checked(endpoint, params=None, post=False) -> dict[str, Any]`:
     - Bắt buộc phản hồi là `dict` hợp lệ và `res.get("code") == 0`.
     - Nếu HTTP lỗi, `non-json`, hoặc `code != 0` → ném `RouterError` kèm thông tin `endpoint`, `code`, `msg` (thêm thuộc tính `code` trên `RouterError` để tầng trên phân biệt lỗi mạng/timeout với lỗi logic từ Router).
   - Bổ sung retry nhẹ cho lỗi kết nối nhất thời (`RemoteDisconnected`, `ConnectionResetError`, HTTP 502/503) đối với các lệnh đọc GET (idempotent).
2. **`backend/app/services/device_service.py` & `backend/app/routers/wifi.py`**:
   - Thay `self._sync_lock` riêng lẻ bằng khóa dùng chung `self._router_lock = threading.RLock()` (hoặc phương thức `with self.router_exclusive():`) cho **TẤT CẢ** thao tác chạm Router:
     - `sync_from_router()`, `enforce_expired_access()`, `manage_device()`, `set_access_policy()`, `delete_device()`, `reconcile_discrepancies()`, `start_pairing()`, `stop_pairing()`, `switch_filter_mode()`, `rename_device()`, `block_device()`, `set_whitelist()`, và `PUT /api/v1/wifi` (qua `device_service.update_wifi(...)` hoặc giữ cùng lock).
   - `GET /api/v1/devices?source=db`: **KHÔNG cần `_router_lock`** → giữ nguyên hiệu năng đọc SQLite `<5ms`.
   - **Coalescing / Min-Interval cho `POST /api/v1/devices/sync`**: Nếu vừa sync thành công trong vòng `3 giây` gần nhất (và không truyền `force=True` từ `rescan`), trả luôn DB snapshot mới nhất, tránh bão `/sync` từ nhiều tab/thiết bị.
3. **Kiểm tra nghiêm ngặt trong `sync_from_router()`**:
   - Đọc `dl = self.router.call_checked("misystem/devicelist")` và `wf = self.router.call_checked("xqnetwork/wifi_macfilter_info")`.
   - Luôn đảm bảo đọc `wl_info = self.router.call_checked("xqnetwork/wifi_macfilter_info", params={"model": "1"})` khi `wf_model != 1` hoặc `not wf_enable` (và khi `wf_model == 1` vẫn kiểm tra `wf.get("macfilter")` là `list`, không chấp nhận `None` khi lỗi).
   - Nếu **bất kỳ lời gọi cốt lõi nào thất bại** → **KHÔNG gọi `sync_poll_snapshot()` và KHÔNG ghi đè `ROUTER_DIAG_KEY`**, chỉ cập nhật `last_sync_error`, `last_sync_error_at`, tăng `consecutive_sync_errors` trong `ROUTER_DIAG_KEY`, và giữ nguyên trạng thái `router_whitelisted` đang tin cậy trong SQLite!

---

### Lớp 2: Giao Thức Ghi Xác Minh Thực Tế Cho Xiaomi AX3000 (Verified Write & Bug Fixes)
1. **Hàm chuẩn `_apply_whitelist_membership(mac, allow: bool, name: str | None) -> dict`**:
   - Chạy bên trong `_router_lock`.
   - Chỉ gọi `edit_device(model=0, option=1)` (gỡ Blacklist) **khi và chỉ khi** `existing.get("router_blocked") == 1` (hoặc Router đang ở Blacklist), **KHÔNG gọi vô điều kiện** khi đang ở Whitelist.
   - Chèn pacing nhỏ (`0.25s`) giữa các lệnh ghi liên tiếp tới Router để UCI/hostapd kịp commit.
   - **Read-After-Write Verification**:
     - Sau khi gọi `edit_device(model=1, option=0/1)`, chờ `0.25s` rồi gọi `call_checked("xqnetwork/wifi_macfilter_info", params={"model": "1"})`.
     - Kiểm tra `(mac in wl_macs) == allow`.
     - Nếu chưa khớp (do độ trễ commit của AX3000), chờ `0.6s` đọc lại lần 2; nếu vẫn chưa khớp → thử gửi lại `edit_device` 1 lần + đọc lại lần cuối.
     - Trả về trạng thái **đã xác minh thực tế (`verified_whitelisted`)**.
   - **Xử lý Ambiguous Timeout**:
     - Nếu `edit_device` gặp `RouterError` do timeout/disconnect (lúc Router reload Wi-Fi), chờ `1.0s` rồi đọc lại `wifi_macfilter_info?model=1`. Nếu Router thực tế ĐÃ áp dụng đúng trạng thái mong muốn (`(mac in wl_macs) == allow`), coi là **THÀNH CÔNG** và cập nhật SQLite đồng bộ thay vì ném 502 gây lệch!
   - **Tách riêng đổi tên (`POST edit_device(mac, name)`)**: chỉ gọi khi tên thực sự thay đổi so với `router_name`, sau bước verify Whitelist + pacing `0.2s`, lỗi đổi tên không làm thất bại bước cấp phép và được log rõ.
   - Ghi nhận mốc `self._last_write_monotonic = time.monotonic()` để tạo **Write Cooldown (`5s`)** sau thao tác ghi.
2. **Sửa triệt để 3 hàm dễ gây lệch**:
   - `_revoke_router_access()`: dùng `call_checked` cho `wifi_macfilter_info`; **tuyệt đối KHÔNG fallback sang `set_wifi_macfilter(enable=1, model=0)`** khi ở chế độ quản lý Whitelist hoặc khi API lỗi!
   - `enforce_expired_access()`:
     - Chạy bên trong `_router_lock`.
     - Dùng `_apply_whitelist_membership(mac, allow=False)` (có kiểm tra `code == 0` + read-after-write verify).
     - Nếu gọi Router thất bại → **KHÔNG** cập nhật `desired_allowed=0` hay xóa `access_expires_at`; ghi `sync_status='push_failed'`, `sync_error=...` để chu kỳ Poller 15s sau tự thử lại!
     - Nếu MAC hết giờ là **MAC cuối cùng trong Whitelist** → không tự set `desired_allowed=0` tạo lệch giả, thay vào đó đánh dấu `sync_status='push_failed'`, `sync_error='Không thể tự chặn thiết bị cuối cùng trong Whitelist'` và ghi `operation_logs` cảnh báo 1 lần.
   - `delete_device()`:
     - Dùng `call_checked` đọc `wifi_macfilter_info?model=1`; nếu Router không kết nối được → trả lỗi rõ ràng (hoặc không âm thầm bỏ qua gỡ Whitelist). Khi MAC có trong Whitelist, gỡ qua `_apply_whitelist_membership(mac, allow=False)`.

---

### Lớp 3: Pairing Mode Bền Vững Qua SQLite & Startup Recovery
1. **Lưu trạng thái Pairing vào `app_state` với key `pairing_state_v1`**:
   - JSON: `{"active": true, "expires_at": "...", "baseline_macs": [...], "restore_pending": false}`.
2. **Thứ tự thao tác an toàn trong `_router_lock`**:
   - `start_pairing()`:
     1. Trong `_router_lock`, gọi `call_checked("xqnetwork/wifi_macfilter_info", params={"model": "1"})` xác nhận `baseline` không rỗng.
     2. Ghi `pairing_state_v1` (`active=True`) và set `self._pairing_active = True` **TRƯỚC** khi gọi `set_wifi_macfilter(enable=0, model=1)` (nếu lệnh Router lỗi thì rollback `pairing_state_v1` và `_pairing_active = False`).
   - `stop_pairing(restore_whitelist=True)`:
     1. Trong `_router_lock`, nếu `restore_whitelist=True`: gọi `call_checked("xqnetwork/set_wifi_macfilter", params={"enable": "1", "model": "1"})` và **verify lại `wifi_macfilter_info` có `enable == 1` và `model == 1`**!
     2. Nếu gọi Router thất bại → đặt `restore_pending = True` trong `pairing_state_v1`, giữ cờ để Poller tự retry đóng Pairing ở mỗi chu kỳ 15s (KHÔNG nuốt lỗi và KHÔNG để Router hở Wi-Fi!).
     3. Chỉ khi Router đã xác nhận khóa Whitelist thành công mới xóa `pairing_state_v1`, set `_pairing_active = False`, và cập nhật `ROUTER_DIAG_KEY`.
3. **Startup Recovery (`main.py` lifespan & `BackgroundPoller`)**:
   - Khi Backend khởi động (`DeviceService.recover_pairing_on_startup()`): đọc `pairing_state_v1`:
     - Nếu `active=True` và (`now >= expires_at` hoặc `restore_pending=True`) → lập tức gọi `stop_pairing(restore_whitelist=True, actor="startup_recovery")`.
     - Nếu `active=True` và còn hạn → khôi phục trạng thái + đặt lại `Timer` cho thời gian còn lại.
   - Khi shutdown (`main.py` finally): chỉ hủy `threading.Timer` trong RAM (`cancel_pairing_timer()`), **KHÔNG xóa `pairing_state_v1` trong SQLite**, để lần khởi động lại biết chắc cần khóa lại Whitelist!
   - Trong `BackgroundPoller.poll_once()`: trước khi bỏ qua poll vì `is_pairing_active`, kiểm tra nếu Pairing đã quá hạn hoặc `restore_pending=True` thì tự động gọi `stop_pairing(restore_whitelist=True, actor="timer_24x7")`!

---

### Lớp 4: DB-First Sync State, Debounce & Safe Auto-Reconcile (Self-Healing)
1. **Migration SQLite idempotent (`backend/app/db/database.py`, `repositories.py`)**:
   - Bổ sung 4 cột mới trên bảng `devices` (tương thích ngược 100%):
     - `sync_status TEXT NOT NULL DEFAULT 'synced'` (`synced | pending_push | push_failed`)
     - `sync_error TEXT NOT NULL DEFAULT ''`
     - `last_policy_updated_at TEXT`
     - `drift_streak INTEGER NOT NULL DEFAULT 0` (đếm số chu kỳ poll hợp lệ liên tiếp thấy lệch)
2. **Cấu hình mới trong `backend/app/config.py`**:
   - `auto_reconcile_enabled: bool = True`
   - `auto_reconcile_min_streak: int = 2` (chỉ tự chữa sau **2 chu kỳ poll hợp lệ liên tiếp** ~30 giây xác nhận lệch thật, chống báo giả/anti-flap)
   - `auto_reconcile_cooldown_seconds: int = 60` (giới hạn tần suất tối đa 1 lần/60s)
   - `auto_reconcile_max_ratio: float = 0.5` (ngắt mạch an toàn nếu >50% thiết bị managed bị lệch cùng lúc → nghi ngờ Router factory reset/lỗi firmware → chỉ cảnh báo Admin, không tự đẩy mù quáng)
   - `write_sync_grace_seconds: float = 5.0` (không tăng `drift_streak` trong 5s ngay sau thao tác ghi)
3. **Cơ chế Safe Auto-Reconcile (`DeviceService.auto_reconcile_if_needed()`)**:
   - Chạy cuối mỗi chu kỳ `sync_from_router()` thành công (khi không trong Pairing Mode và `consecutive_sync_errors == 0`):
     - **Phạm vi tự chữa an toàn**:
       - `missing_on_router` (DB: managed + allowed, Router: thiếu) → tự động đẩy lên Router (`_apply_whitelist_membership(mac, True)`).
       - `unexpected_on_router` (DB: managed + blocked, Router: vẫn cho phép) → tự động gỡ khỏi Router (`_apply_whitelist_membership(mac, False)`, luôn giữ `len(wl_macs) > 1`).
       - `filter_mode_mismatch` (khi DB đang quản lý ở chế độ Whitelist, `desired_filter_mode == 'whitelist'`, không trong Pairing Mode, và Router có >= 1 MAC Whitelist) → tự bật lại `set_wifi_macfilter(enable=1, model=1)`!
       - **Lưu ý với `unmanaged_whitelisted`**: Nếu thiết bị đang `deleted` trong DB (do Admin từng xóa nhưng lệnh gỡ trước bị rớt) → tự gỡ an toàn; còn nếu thiết bị mới ở `pending` mà xuất hiện trong Whitelist Router → **không tự ý gỡ mù**, giữ cảnh báo để Admin quyết định (tránh đá nhầm thiết bị quan trọng nếu có ai đó từng dùng web gốc của Router).
     - **Ngắt mạch an toàn (Circuit Breaker)**:
       - Nếu số lượng lệch vượt `auto_reconcile_max_ratio` (khi `managed_count >= 4`) hoặc thất bại liên tiếp 3 lần → dừng auto-reconcile, ghi `operation_logs(status="error")` và hiển thị banner cảnh báo đỏ trên UI.
     - Mọi thao tác tự chữa thành công đều ghi rõ trong `operation_logs` (`action="auto_reconcile"`, `actor="reconciler_24x7"`).
4. **Cập nhật chế độ Filter Mode mong muốn (`desired_filter_mode` trong `app_state`)**:
   - Khi Admin chủ động chuyển sang Blacklist qua `switch_filter_mode("blacklist")`, lưu `desired_filter_mode = "blacklist"` vào `app_state` để `_compute_discrepancies()` không báo sai lệch `filter_mode_mismatch` vô lý! Mặc định vẫn là `"whitelist"`.

---

### Lớp 5: Cập Nhật Diagnostics & Frontend (`frontend/src/`)
1. **Giữ nguyên bề mặt API bảo mật (không thêm endpoint mới)**:
   - Mở rộng trường `diagnostics` trong `GET /api/v1/devices`:
     - `router_reachable: bool`
     - `consecutive_sync_errors: int`
     - `last_sync_error: str | None`
     - `last_auto_reconcile_at: str | None`
     - `auto_reconcile_enabled: bool`
   - Mở rộng trường trên mỗi `DeviceItem`: `sync_status` (`synced | pending_push | push_failed`), `sync_error`.
2. **Frontend (`frontend/src/pages/DevicesPage.tsx`, `types.ts`, `utils/formatters.ts`)**:
   - Phân biệt trực quan 2 trạng thái trên thanh trạng thái / banner:
     - **Router tạm mất kết nối (`router_reachable === false`)**: hiển thị badge vàng nhẹ *"Router tạm bận / mất kết nối — đang dùng dữ liệu SQLite"* thay vì báo sai lệch dữ liệu!
     - **Sai lệch thật (`discrepancy_count > 0`)**: giữ banner cảnh báo kèm 2 nút Đẩy DB → Router / Cập nhật DB ← Router.
   - Bổ sung nhãn tiếng Việt trong `operationActionLabel` cho `auto_reconcile`, `startup_recovery`.
   - Khi đồng hồ đếm ngược trên Frontend chạm `0`, chờ nhẹ `1.5s` trước khi gọi `loadFromDb()` (để Poller phía Backend xử lý) và chỉ gọi `/sync` tối đa 1 lần sau `3s` nếu vẫn chưa thấy DB cập nhật, tránh bắn đồng loạt nhiều request `/sync`.

---

## 4. Danh Sách Tệp Dự Kiến Thay Đổi

| Tệp | Thay đổi chính |
|---|---|
| `backend/app/config.py` | Thêm cấu hình `auto_reconcile_*`, `write_sync_grace_seconds`, `sync_min_interval_seconds`. |
| `backend/app/db/database.py` | Thêm migration idempotent cho `sync_status`, `sync_error`, `last_policy_updated_at`, `drift_streak`. |
| `backend/app/db/repositories.py` | Cập nhật `sync_poll_snapshot` (bảo vệ không xóa trạng thái khi snapshot không hợp lệ, cập nhật `drift_streak`), bổ sung helper cập nhật `sync_status`/`sync_error`. |
| `backend/app/services/router_client.py` | Thêm `_io_lock` tuần tự hóa HTTP & token refresh, thêm `call_checked()`, thuộc tính `code` trên `RouterError`, retry đọc GET thoáng qua. |
| `backend/app/services/device_service.py` | Thay lock toàn cục `_router_lock`, viết `_apply_whitelist_membership()` (pacing + read-after-write verify + ambiguous timeout recovery), sửa `sync_from_router()`, `_revoke_router_access()`, `enforce_expired_access()`, `delete_device()`, persist `pairing_state_v1` + `recover_pairing_on_startup()`, thêm `auto_reconcile_if_needed()` với safety guards & circuit breaker, lưu `desired_filter_mode`. |
| `backend/app/services/poller.py` | Xử lý tự đóng Pairing quá hạn / `restore_pending` ngay trong `poll_once()`, ghi nhận lỗi sync minh bạch vào `ROUTER_DIAG_KEY` mà không làm hỏng cache DB. |
| `backend/app/routers/wifi.py` | Điều phối `PUT /api/v1/wifi` đi qua cùng `_router_lock` của `DeviceService` và đặt Write Cooldown để Poller không đọc trúng lúc Wi-Fi đang restart. |
| `backend/app/routers/devices.py` | Hỗ trợ `force` sync cho `/rescan`, giữ nguyên coalescing cho `/sync`. |
| `backend/app/main.py` | Gọi `device_service.recover_pairing_on_startup()` khi startup; khi shutdown chỉ hủy Timer trong RAM (giữ `pairing_state_v1` trong SQLite để recovery). |
| `backend/tests/test_backend.py` | Bổ sung bộ unit/integration test toàn diện cho tất cả 6 kịch bản lỗi đã phân tích. |
| `frontend/src/types.ts`, `utils/formatters.ts`, `pages/DevicesPage.tsx` | Hiển thị `router_reachable` / `last_sync_error` tách biệt với drift, thêm nhãn `auto_reconcile`, giảm gọi `/sync` thừa. |

---

## 5. Kế Hoạch Kiểm Thử & Xác Minh (Verification Plan)

1. **Automated Tests (`pytest -v` trong `backend/`)** — bổ sung test mô phỏng chính xác 6 nguyên nhân gốc:
   - `test_race_condition_sync_does_not_clobber_concurrent_mutation`: mô phỏng `sync_from_router()` chạy chậm đúng lúc `set_access_policy()` ghi → đảm bảo không bị ghi đè ngược `router_whitelisted`, `discrepancy_count == 0`.
   - `test_transient_router_error_401_500_does_not_wipe_db_whitelist`: mô phỏng `wifi_macfilter_info` trả `{"code": 401}` hoặc `{"code": 500}` hoặc `non-json` → xác minh `router_whitelisted` trong DB giữ nguyên, `discrepancy_count == 0`, `diagnostics.router_reachable == False`, `consecutive_sync_errors == 1`.
   - `test_revoke_and_expire_do_not_switch_to_blacklist_or_lie_on_failure`: mô phỏng lỗi khi gọi `edit_device` trong `enforce_expired_access()` và `_revoke_router_access()` → xác minh Router KHÔNG bị chuyển sang Blacklist (`model=0`), DB giữ nguyên trạng thái để retry ở chu kỳ sau.
   - `test_read_after_write_verify_and_ambiguous_timeout_recovery`: mô phỏng lệnh `edit_device` áp dụng thành công trên Router nhưng ném `TimeoutError` → xác minh Backend đọc lại xác nhận thành công và cập nhật DB khớp 100%; mô phỏng Router trả `code: 0` nhưng bỏ sót ghi → Backend tự retry và verify khớp.
   - `test_pairing_persists_across_restart_and_auto_recovers`: mở Pairing → mô phỏng restart app (`create_app` mới dùng chung file SQLite) sau khi hết hạn → xác minh `recover_pairing_on_startup()` tự động khóa lại Whitelist trên Router!
   - `test_safe_auto_reconcile_and_circuit_breaker`: mô phỏng Router rơi 1 MAC sau 2 chu kỳ poll hợp lệ → Auto-Reconcile tự đẩy lại về `0` sai lệch và ghi `operation_logs`; mô phỏng >50% thiết bị bị lệch cùng lúc → Circuit Breaker kích hoạt, KHÔNG tự đẩy mù mà báo cảnh báo.
2. **Build & Syntax Check**:
   - `python -m py_compile` toàn bộ `backend/app/**/*.py`.
   - `npm run build` trong `frontend/`.
3. **Kiểm chứng thực tế trên Mac M1 Pro + Xiaomi AX3000 thật**:
   - Thao tác cấp phép / chặn / hẹn giờ liên tiếp trên 3 thiết bị trong khi Poller chạy 15s/lần → xác nhận `discrepancy_count == 0`, không còn tình trạng báo lệch giả.
   - Theo dõi bảng `operation_logs` và log dịch vụ `mi-router-backend.log` trong 24 giờ.
