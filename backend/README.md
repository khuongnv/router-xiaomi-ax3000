# Mi Router AX3000 — Backend 24/7 (Mac M1 Pro + Tailscale)

FastAPI + SQLite (WAL) + JWT Auth + Background Poller 24/7 phục vụ đồng thời:
- **REST API `/api/v1/*`** cho Web Frontend (`frontend/`) và Mobile App mới (`mobile/` — Mi Wi-Fi Guard).
- **Web SPA static** từ `../frontend/dist/` trên cùng 1 cổng (`8088`).

## 1. Chạy thử local (Windows / macOS)

```powershell
Copy-Item backend\.env.example backend\.env
# Điền ROUTER_PASSWORD và ADMIN_PASSWORD trong backend/.env

cd backend
.\.venv\Scripts\uvicorn.exe app.main:app --host 0.0.0.0 --port 8088 --reload
```

Mở trình duyệt tại `http://127.0.0.1:8088` (Swagger API docs tại `http://127.0.0.1:8088/api/docs`).

## 2. Chạy kiểm thử tự động

```powershell
cd backend
.\.venv\Scripts\python.exe -m pytest -v
```

## 3. Triển khai chạy 24/7 trên Mac M1 Pro (`100.111.29.5`)

Từ máy Windows (đã bật Tailscale và cài `paramiko`):

```powershell
$env:MAC_PASSWORD="<ssh_password>"
python backend/deploy/deploy_mac.py --host 100.111.29.5 --user khuongnv
```

Lần đầu triển khai trên Mac M1 Pro:
1. Mở `~/services/mi-router-ax3000/backend/.env` trên Mac và điền `ROUTER_PASSWORD`, `ADMIN_PASSWORD`, `JWT_SECRET_KEY`.
2. Khởi động lại dịch vụ `launchd`:
   ```bash
   launchctl kickstart -k gui/$(id -u)/com.khuongnv.mirouter
   ```
3. Kiểm tra từ mọi máy có Tailscale: `http://100.111.29.5:8088/api/v1/health`.
4. Xem log chạy nền trên Mac:
   ```bash
   tail -f ~/Library/Logs/mi-router-backend.log ~/Library/Logs/mi-router-backend.err.log
   ```
