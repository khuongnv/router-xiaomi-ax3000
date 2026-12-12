# PLAN 20261212-07 — WEB LAB: Đồng bộ 4 tab Thiết bị cố định & nút Rescan từ Router

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `web-app/` (`static/index.html`)
- **Phụ trách**: `web-lab-specialist`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Mục tiêu

Giữ đồng bộ logic & trải nghiệm giữa **Web Lab (`web-app/static/index.html`)** và **Mobile App (`mobile-app/`)**:
1. Thống nhất **4 tab bộ lọc cố định** (`Tất cả`, `Online`, `Cho phép`, `Chưa phép`) cho cả chế độ **Whitelist** và **Blacklist** (đều lọc theo `x.allowed`), khởi tạo mặc định hướng Whitelist (`wfEnable: true, wfModel: 1`) để không giật đổi số tab khi tải.
2. Bổ sung nút **`↻ Rescan từ router`** (hiện rõ khi đang xem tab `Chưa phép` hoặc có thiết bị ẩn) để xoá danh sách ẩn cục bộ và quét khôi phục toàn bộ thiết bị trực tiếp từ router.

---

## 2. Chi tiết thay đổi (`web-app/static/index.html`)

1. Khởi tạo `devDiag = { isAp: false, wfEnable: true, wfModel: 1, activeRuleCount: 0 }`.
2. Trong `renderDev()`:
   - Luôn dựng 4 tab cố định cho cả 2 chế độ:
     - `all`: `Tất cả`
     - `online`: `Online`
     - `allowed`: `Cho phép` (`devAll.filter(x => x.allowed).length`)
     - `denied`: `Chưa phép` (`devAll.filter(x => !x.allowed).length`)
   - Khi `devTab === 'denied'` (hoặc `devHiddenCount > 0`), hiển thị nút **`Rescan từ router`** gọi `rescanDevicesFromRouter()` (xoá `HIDDEN_KEY` trong `localStorage` rồi gọi `loadDev()` và hiện toast xác nhận).
   - Mọi dữ liệu động tiếp tục đi qua `esc(...)`.

---

## 3. Kế hoạch kiểm chứng

1. `python -m py_compile web-app/server.py web-app/router_client.py` → PASS.
2. Kiểm tra trên Web Lab local (`http://127.0.0.1:8088`) các tab `Tất cả / Online / Cho phép / Chưa phép` và nút `Rescan từ router`.
