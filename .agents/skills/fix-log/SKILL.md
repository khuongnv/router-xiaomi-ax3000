---
name: fix-log
description: "Handle unexpected bug fixes in Web App or Flutter code and write FIX logs. Use when user says /fix, bug fix, hotfix, debug issue, sua loi."
user-invocable: true
---

# Fix Log

## Purpose
Xử lý lỗi phát sinh ngoài kế hoạch trên `web-app/` hoặc `mobile-app/`, ghi nhận vào `docs/fixes/` và gửi thông báo Telegram.

## Procedure
1. **Gửi thông báo bắt đầu vá lỗi**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "FIX_START" -TaskName "<tên_lỗi>" -Description "Bắt đầu điều tra nguyên nhân gốc rễ và xử lý sự cố"
   ```
2. **Phân tích nguyên nhân gốc rễ và áp dụng bản vá tối thiểu, an toàn**.
3. **Tạo tài liệu vá lỗi**: `docs/fixes/FIX_YYYYMMDD_XX_BUGFIX.md` (mô tả lỗi, nguyên nhân gốc rễ, file đã sửa, cách kiểm thử xác nhận).
4. **Gửi thông báo hoàn tất vá lỗi**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "FIX_FINISH" -TaskName "<tên_lỗi>" -Description "Đã khắc phục sự cố và cập nhật nhật ký vá lỗi" -ImpactedFiles @("docs/fixes/FIX_YYYYMMDD_XX_BUGFIX.md", "<file mã nguồn đã sửa>")
   ```
5. Báo cáo nguyên nhân và kết quả xác minh cho người dùng.
