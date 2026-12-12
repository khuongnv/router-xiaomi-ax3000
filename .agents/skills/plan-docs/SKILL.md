---
name: plan-docs
description: "Create implementation plans for Mi Router AX3000 modules (Web Lab / Router API, Flutter UI, Build & Release Config). Use when user says /plan, lap ke hoach, viet tai lieu trien khai."
user-invocable: true
---

# Plan Docs

## Purpose
Lập kế hoạch triển khai chi tiết trước khi sửa mã nguồn cho `web-app/` hoặc `mobile-app/`, đồng thời gửi thông báo tiếng Việt lên Telegram (nếu đã cấu hình `docs/.telegram`).

## Mandatory Safety Rules
- ⚠️ **KHI LẬP PLAN: TUYỆT ĐỐI KHÔNG SỬA MÃ NGUỒN HOẶC CHẠY LỆNH GÂY BIẾN ĐỔI ỨNG DỤNG.**
- Đọc và tuân thủ các quy chuẩn trong `docs/rules/`:
  - `docs/rules/rule_router_api.md`
  - `docs/rules/rule_flutter_architecture.md`
  - `docs/rules/rule_ui_ux_liquid_glass.md`
  - `docs/rules/rule_git_deployment.md`
  - `docs/rules/rule_telegram_notifications.md`

## Procedure
1. **Gửi thông báo bắt đầu Plan**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "PLAN_START" -TaskName "<tên_chức_năng>" -Description "Bắt đầu lập kế hoạch triển khai: <tên_chức_năng>"
   ```
2. **Tạo tài liệu Plan trong `docs/plans/`** (chỉ tạo file cho phân hệ bị ảnh hưởng):
   - `docs/plans/PLAN_YYYYMMDD_XX_ROUTER_WEB.md`: Giao thức LuCI API, `web-app/router_client.py`, `server.py`, `static/index.html`.
   - `docs/plans/PLAN_YYYYMMDD_XX_FLUTTER_UI.md`: Màn hình Flutter, Liquid Glass widgets, `RouterApi`, `CredentialsStore`, Android/iOS UX.
   - `docs/plans/PLAN_YYYYMMDD_XX_BUILD_CONFIG.md`: `pubspec.yaml`, Android/iOS manifest & Info.plist, GitHub Actions CI/CD.
3. **Gửi thông báo hoàn tất Plan**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "PLAN_FINISH" -TaskName "<tên_chức_năng>" -Description "Đã hoàn tất tài liệu kế hoạch triển khai" -ImpactedFiles @("docs/plans/PLAN_YYYYMMDD_XX_...") -Status "Chờ người dùng phê duyệt"
   ```
4. Thông báo danh sách file plan cho người dùng và chờ xác nhận trước khi thực thi (`/process`).
