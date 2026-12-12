# 📦 PROCESS: Chuyển Đổi Blacklist ↔ Whitelist & Toggle Switch Apple HIG Trên Web Lab

- **Liên kết Plan**: `docs/plans/PLAN_20261212_03_ROUTER_WEB.md`
- **Ngày thực hiện**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html`

## 1. Thay Đổi Đã Triển Khai
- `[Modified]` `web-app/static/index.html`:
  - Thêm thanh chuyển đổi chế độ **Blacklist ↔ Whitelist** (`#devModeBar`, `.mode-bar`, `.seg`) ngay đầu tab Thiết bị.
  - Cài đặt `switchFilterMode(targetModel)` với quy trình an toàn 3 bước khi bật Whitelist: thêm toàn bộ thiết bị đang online vào `model=1` -> gọi lại `wifi_macfilter_info?model=1` xác minh danh sách không rỗng -> kích hoạt `set_wifi_macfilter(enable=1, model=1)`.
  - Thay toàn bộ nút chữ chặn/cho phép bằng **Apple-style Toggle Switch** (`.sw` `44×26px` chuyển động đàn hồi: BẬT xanh = Cho phép Wi-Fi, TẮT đỏ mờ = Chặn Wi-Fi) + icon button `✎` đổi tên, kèm bảo vệ chống gỡ thiết bị cuối cùng trong Whitelist.
  - Bổ sung nút tiện ích `+ Thêm X máy đang online vào Whitelist` và tab lọc thích ứng (`Được phép` / `Chưa phép` khi ở Whitelist).
