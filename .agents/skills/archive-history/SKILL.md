---
name: archive-history
description: "Archive docs/plans, docs/processes, docs/fixes into one HISTORY file and clean source files. Use when user says /history, archive logs, tong hop lich su."
user-invocable: true
---

# Archive History

## Purpose
Tổng hợp toàn bộ tài liệu trong `docs/plans/`, `docs/processes/`, `docs/fixes/` vào một tệp lịch sử duy nhất `docs/history/HISTORY_YYYYMMDD.md` và gửi thông báo Telegram.

## Procedure
1. Quét và đọc tất cả tệp `.md` trong `docs/plans/`, `docs/processes/`, `docs/fixes/` (trừ `.gitkeep`).
2. Tổng hợp có cấu trúc vào `docs/history/HISTORY_YYYYMMDD.md` (nếu trùng ngày thêm `_v2`, `_v3`...).
3. **Hỏi xác nhận người dùng** trước khi xóa các file `.md` nguồn con (giữ nguyên thư mục và `.gitkeep`).
4. Gửi thông báo Telegram (`-Action "CUSTOM" -TaskName "ARCHIVE-HISTORY"`).
