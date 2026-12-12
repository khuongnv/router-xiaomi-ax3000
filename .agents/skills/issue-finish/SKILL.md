---
name: issue-finish
description: "Finish an issue by merging into develop branch, pushing to origin, cleaning local branch, and sending finish notification to Telegram. Use when user says FINISH [issue_name], hoan thanh task, ket thuc task."
user-invocable: true
---

# Issue Finish

## Purpose
Đóng nhánh chức năng, tích hợp vào `develop`, đẩy lên remote, dọn nhánh local và gửi thông báo hoàn thành lên Telegram.

## Procedure
1. Kiểm tra `git status` sạch; khuyến nghị chạy `python -m py_compile` và `flutter analyze` + `flutter test` trước khi merge.
2. Merge vào `develop` với `--no-ff`, đẩy lên `origin`, và xóa nhánh local (`git branch -d feature/<issue_name>`).
3. **Gửi thông báo Telegram**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "TASK_FINISH" -TaskName "<issue_name>" -Branch "develop" -Description "Đã hoàn thành và tích hợp nhánh feature/<issue_name> vào develop"
   ```
4. Báo cáo kết quả cho người dùng.
