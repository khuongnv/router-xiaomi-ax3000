# 📦 PROCESS: Nút Dọn Thiết Bị Offline (Clean) Trên Web Lab

- **Liên kết Plan**: `docs/plans/PLAN_20261212_04_ROUTER_WEB.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `web-app/static/index.html`:
  - Thêm lưu trữ `localStorage` `mirouter_hidden_macs_v1` và hàm `isCleanable(dev)` (chỉ dọn thiết bị `offline` và không nằm trong Whitelist/Blacklist).
  - Bổ sung auto-unhide trong `loadDev()` để tự động hiện lại khi thiết bị kết nối lại (`online`) hoặc có rule lọc.
  - Thêm nút `🧹 Clean (N)` (kèm xác nhận & xóa luôn `lastSeen` cũ của các MAC đã dọn) và nút `Hiện lại (M)` để khôi phục lịch sử bất cứ lúc nào.
