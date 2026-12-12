# 📦 PROCESS: Hiển Thị Thời Gian Cuối Sử Dụng Mạng Trên Web Lab

- **Liên kết Plan**: `docs/plans/PLAN_20261212_02_ROUTER_WEB.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `web-app/static/index.html`:
  - Lưu bền vững `lastSeen` theo MAC trong `localStorage` (`mirouter_last_seen_v1`, giới hạn 500 MAC).
  - Tự động ghi nhận mốc hoạt động của các máy online trong cả `loadDash()` và `loadDev()`.
  - Trích xuất thời lượng phiên (`extractSessionSec`) từ `ip[].online` / `statistics.online` / `misystem/status` và timestamp tuyệt đối từ router nếu có (`extractRouterLastSeenMs`).
  - Thêm cột **Dùng gần nhất** (`Đang dùng · Phiên ...`, `Vừa dùng xong`, `X phút trước`, `Hôm nay`, `Hôm qua`, `dd/MM HH:mm`, `Chưa ghi nhận`) và sắp xếp danh sách ưu tiên máy đang online -> offline dùng gần nhất.
