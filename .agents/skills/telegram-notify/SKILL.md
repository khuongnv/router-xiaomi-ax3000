---
name: telegram-notify
description: "Send professional Vietnamese notifications to the Telegram channel. Use when user says /notify, /telegram, gui thong bao telegram, bao cao tien do."
user-invocable: true
---

# Telegram Notify

## Purpose
Gửi thông báo tiến độ tiếng Việt chuẩn hóa lên kênh Telegram của dự án **Mi Router AX3000**.

## Credentials
Sao chép `.inv_simple` thành `.inv` (file chỉ lưu local, đã nằm trong `.gitignore`) và điền:
- `TELEGRAM_BOT_TOKEN`
- `TELEGRAM_CHANNEL_ID`

## Execution
```powershell
powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 `
    -Action "CUSTOM" `
    -TaskName "<Tên công việc>" `
    -Title "<Tiêu đề thông báo>" `
    -Description "<Nội dung mô tả tiếng Việt>"
```
Hoặc Python (macOS/Linux/Windows):
```bash
python .agents/scripts/send_telegram.py --action CUSTOM --task-name "<Tên Task>" --title "<Tiêu đề>" --description "<Mô tả>"
```
