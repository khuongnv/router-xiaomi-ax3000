# PROCESS 20261212-09 — ROUTER & WEB LAB: Thêm thiết bị mới ở chế độ Whitelist

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_09_ROUTER_WEB.md`
- **Phụ trách**: `router-api-specialist`, `web-lab-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Xác minh API trên Router Xiaomi AX3000 thật (`RA80 / 1.0.46`)

- `xqnetwork/wifi_macfilter_info`: xác nhận `enable=1, model=1, wl_count=6`.
- `xqnetwork/edit_device?mac=00:11:22:33:44:55&model=1&option=0&name=TestManualAdd`: trả về `{'code': 0}`, xuất hiện tức thì trong `wifi_macfilter_info?model=1` (`wl_count: 6 → 7`).
- Dọn sạch MAC test (`option=1`): trả về `{'code': 0}`, `wl_count` trở về `6`.

---

## 2. Thay đổi trên Web Lab (`web-app/static/index.html`)

- Bổ sung nút **`+ Thêm máy mới`** trên thanh chế độ `#devModeBar` (khi đang ở Whitelist hoặc đang mở ghép nối).
- Bổ sung panel `#devAddBox` gồm 2 chế độ:
  1. **Ghép nối nhanh (Mở cửa tạm 3 phút)**: tạm tắt chặn (`enable=0&model=1`), đếm ngược `03:00`, quét máy mới mỗi 3 giây, nút `+ Duyệt vào Whitelist` và tự động khoá lại (`enable=1&model=1`) khi hết giờ hoặc bấm `Hoàn tất & Khoá lại`.
  2. **Nhập MAC thủ công**: chuẩn hoá mọi định dạng MAC, cảnh báo MAC ngẫu nhiên (LAA) và thêm thẳng không cần mở cửa Wi-Fi.
- Toàn bộ nội dung động được thoát qua `esc(...)`.

---

## 3. Kết quả kiểm chứng

- `python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py`: **PASS**.
- Kiểm chứng trực tiếp API trên Xiaomi AX3000 thật: **PASS**.
