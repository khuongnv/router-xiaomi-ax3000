# PROCESS 20261212-06 — WEB LAB: Đồng bộ chuyển Blacklist ↔ Whitelist sang tab Hệ thống

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_06_ROUTER_WEB.md`
- **Phụ trách**: `web-lab-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **Cập nhật `web-app/static/index.html`**:
   - Tab **Hệ thống (`loadSys()`)**: Nạp thêm `xqnetwork/wifi_macfilter_info` và hiển thị thẻ **Kiểm soát truy cập Wi-Fi (MAC Filter)** chứa nút chuyển chế độ `Blacklist` / `Whitelist`.
   - Cập nhật `switchFilterMode()` để luôn gọi tươi `misystem/devicelist` khi chuyển sang Whitelist từ tab Hệ thống (không phụ thuộc đã mở tab Thiết bị trước hay chưa) và tự làm mới đúng tab đang hiển thị.
   - Tab **Thiết bị (`renderDev()`)**: Thay thanh chuyển chế độ lớn bằng badge trạng thái chỉ đọc (`● Whitelist · N cho phép` / `● Blacklist · N đang chặn`) kèm nút `Đổi chế độ trong Hệ thống →` gọi `go('sys')`; bỏ emoji thừa trên các nút bộ lọc `#devTabs`.

---

## 2. Kết quả kiểm chứng

- `python -m py_compile web-app/server.py web-app/router_client.py`: **PASS** (Exit 0).
