---
name: process-log
description: "Implement Web App and Flutter code after approved plan and write PROCESS execution logs. Use when user says /process, thuc thi plan, ghi nhat ky thuc thi."
user-invocable: true
---

# Process Log

## Purpose
Triển khai mã nguồn theo kế hoạch đã duyệt trong `docs/plans/` và lập nhật ký thực thi trong `docs/processes/`, kèm thông báo Telegram.

## Safety Rules
- Chỉ thực hiện sau khi kế hoạch được người dùng phê duyệt.
- Tuân thủ `docs/rules/rule_router_api.md`, `docs/rules/rule_flutter_architecture.md`, `docs/rules/rule_ui_ux_liquid_glass.md`.
- Không tự động commit/push Git nếu chưa có yêu cầu (`/git`).

## Procedure
1. **Gửi thông báo bắt đầu thực thi**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "PROCESS_START" -TaskName "<tên_chức_năng>" -Description "Bắt đầu triển khai mã nguồn theo kế hoạch đã duyệt"
   ```
2. **Triển khai mã nguồn** (`web-app/` thử nghiệm trước nếu là tính năng router mới, sau đó `mobile-app/`).
3. **Ghi nhận nhật ký thực thi trong `docs/processes/`**:
   - `docs/processes/PROCESS_YYYYMMDD_XX_ROUTER_WEB.md`
   - `docs/processes/PROCESS_YYYYMMDD_XX_FLUTTER_UI.md`
   - `docs/processes/PROCESS_YYYYMMDD_XX_BUILD_CONFIG.md`
4. **Gửi thông báo hoàn tất thực thi**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "PROCESS_FINISH" -TaskName "<tên_chức_năng>" -Description "Đã hoàn tất cập nhật mã nguồn và lập nhật ký thực thi" -ImpactedFiles @("docs/processes/PROCESS_YYYYMMDD_XX_...", "<các file đã sửa>")
   ```
5. Liệt kê các file đã thay đổi và đề xuất chạy kiểm tra build (`/build`).
