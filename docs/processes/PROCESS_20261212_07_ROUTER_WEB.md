# PROCESS 20261212-07 — WEB LAB: Đồng bộ 4 tab Thiết bị cố định & nút Rescan từ Router

- **Ngày thực thi**: 2026-12-12
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261212_07_ROUTER_WEB.md`
- **Phụ trách**: `web-lab-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **Cập nhật `web-app/static/index.html`**:
   - Khởi tạo mặc định `devDiag` hướng Whitelist (`wfEnable: true, wfModel: 1`).
   - Đồng nhất 4 tab bộ lọc cố định (`Tất cả`, `Online`, `Cho phép`, `Chưa phép`) cho cả Whitelist và Blacklist (đều lọc theo `x.allowed` / `!x.allowed`).
   - Bổ sung `rescanDevicesFromRouter()` và hiển thị nút `↻ Rescan` khi xem tab `Chưa phép` hoặc có thiết bị đã ẩn để khôi phục toàn bộ danh sách từ router.

---

## 2. Kết quả kiểm chứng

- `python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py`: **PASS** (Exit 0).
