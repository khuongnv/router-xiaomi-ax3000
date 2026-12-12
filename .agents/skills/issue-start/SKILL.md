---
name: issue-start
description: "Start a new issue/feature branch and send start notification to Telegram. Use when user says START [issue_name], bat dau task, tao nhanh moi."
user-invocable: true
---

# Issue Start

## Purpose
Khởi tạo nhánh làm việc mới theo `docs/rules/rule_git_deployment.md` và gửi thông báo bắt đầu lên Telegram.

## Procedure
1. Đồng bộ nhánh nền tảng (`develop` nếu có, ngược lại tạo `develop` từ `main`).
2. Tạo nhánh mới theo tiền tố chuẩn:
   - `feature/<issue_name>`
   - `bugfix/<issue_name>`
   - `hotfix/<issue_name>` (tạo từ `main`)
3. **Gửi thông báo Telegram**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "TASK_START" -TaskName "<issue_name>" -Branch "feature/<issue_name>" -Description "Bắt đầu triển khai công việc mới trên nhánh feature/<issue_name>"
   ```
4. Báo cáo nhánh đã khởi tạo cho người dùng.
