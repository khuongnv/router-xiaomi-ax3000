---
name: git-sync
description: "Prepare professional Vietnamese commit notes, commit and push to remote repository, and notify Telegram. Use when user says /git, commit push, dong bo git, day code."
user-invocable: true
---

# Git Sync

## Purpose
Chuẩn hóa thông điệp commit tiếng Việt theo Conventional Commits, commit & push an toàn lên GitHub (`https://github.com/khuongnv/router-xiaomi-ax3000`) và gửi thông báo lên Telegram.

## Procedure
1. Kiểm tra trạng thái thay đổi: `git status` (đảm bảo **không** có `web-app/.env` hay `docs/.telegram` trong staging).
2. Chuẩn bị thông điệp Commit tiếng Việt theo `docs/rules/rule_git_deployment.md`:
   - `feat(web|mobile|api): ...`
   - `fix(web|mobile|api): ...`
   - `refactor(...): ...`
   - `perf(...): ...`
   - `chore(...): ...`
   - `docs(...): ...`
3. Thực hiện Commit và Push:
   ```bash
   git add .
   git commit -m "<type>(<scope>): <tiêu đề ngắn tiếng Việt>" -m "<chi tiết thay đổi tiếng Việt>"
   git push
   ```
4. **Gửi thông báo Telegram**:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 -Action "GIT_SYNC" -TaskName "<tiêu đề commit>" -Description "Đã đồng bộ mã nguồn thành công lên GitHub"
   ```
5. Báo cáo hash commit, nhánh và trạng thái push cho người dùng.
