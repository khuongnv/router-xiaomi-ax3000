# 📦 PROCESS: Triển Khai Chẩn Đoán & Chặn Thiết Bị 2 Tầng Trên Web Lab

- **Liên kết Plan**: `docs/plans/PLAN_20261212_01_ROUTER_WEB.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `web-app/tools/diagnose_block.py`, `web-app/static/index.html`

---

## 1. Danh Sách Tệp Thay Đổi
- `[Created]` `web-app/tools/diagnose_block.py`:
  - Công cụ chẩn đoán 100% read-only (chỉ gọi GET): kiểm tra `netmode` (Router vs AP Mode), trạng thái `get_ipv6`, cấu hình `wifi_macfilter_info` (`enable`, `model`, `macfilter`), đối chiếu danh sách thiết bị đang chặn với trạng thái online/sóng Wi-Fi, nhận diện MAC ngẫu nhiên qua bit LAA và trích xuất đoạn mã gọi API chặn thực tế từ `/web/setting/safe`, `/web/home`.
- `[Modified]` `web-app/static/index.html`:
  - Thêm `normMac()`, `isRandMac()`, `extractMacs()` chuẩn hóa địa chỉ MAC chữ hoa và phát hiện Private Wi-Fi Address (LAA).
  - Nâng cấp `loadDev()` gọi thêm `misystem/newstatus` và `xqnetwork/get_ipv6`, tách rõ 2 cờ `wanBlocked` & `wifiBlocked`.
  - Hiển thị banner chẩn đoán `#devDiag` cảnh báo AP Mode, IPv6 đang bật, Wi-Fi Blacklist đang tắt hoặc đang dùng Whitelist.
  - Hỗ trợ **Chặn toàn diện (Wi-Fi Blacklist + WAN)** (`set_mac_filter(wan=0)` + bật `set_wifi_macfilter(enable=1, model=0)` + `edit_device(model=0, option=0)`), giữ tùy chọn **Chỉ WAN**, nút nâng cấp **+ Chặn Wi-Fi** và **Bỏ chặn / Bỏ chặn tất cả** gỡ đồng bộ cả 2 tầng.
  - Bảo vệ an toàn: không tự động chuyển từ Whitelist (`model=1`) sang Blacklist.

## 2. Xác Minh
- `python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py web-app/tools/diagnose_block.py`: **PASS**.
