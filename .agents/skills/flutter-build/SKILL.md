---
name: flutter-build
description: "Verify Web App Python syntax and build/test Flutter mobile app (Android & iOS), sending status notification to Telegram. Use when user says /build, kiem tra build, build apk, build ios, chay test."
user-invocable: true
---

# Web & Flutter Build / Test

## Purpose
Kiểm tra toàn vẹn cả 2 phần của dự án (`web-app/` Python và `mobile-app/` Flutter Android/iOS), chạy static analysis + unit tests + build APK và gửi thông báo trạng thái lên Telegram.

## Procedure

### Bước 1: Gửi thông báo bắt đầu Build lên Telegram
Chạy với `BypassSandbox: true`:
```powershell
powershell -ExecutionPolicy Bypass -File .agents/scripts/send_telegram.ps1 `
    -Action "BUILD_START" `
    -TaskName "MI-ROUTER-BUILD-CHECK" `
    -Description "Bắt đầu kiểm tra cú pháp Web App (Python) và biên dịch ứng dụng Flutter (Android/iOS)" `
    -Details @("python -m py_compile web-app", "flutter analyze & flutter test", "flutter build apk --debug")
```

### Bước 2: Kiểm tra Web App & Flutter App
1. Kiểm tra Python (`web-app/`):
   ```powershell
   python -m py_compile web-app/router_client.py web-app/server.py web-app/tools/probe.py web-app/tools/scan.py
   ```
2. Kiểm tra & Build Flutter (`mobile-app/`):
   ```powershell
   Push-Location mobile-app
   flutter pub get
   flutter analyze
   flutter test
   flutter build apk --debug
   Pop-Location
   ```
   *(Trên macOS có Xcode, chạy thêm `flutter build ios --no-codesign` để kiểm tra build iOS).*

### Bước 3: Gửi thông báo kết quả Build lên Telegram
- Thành công: `-Action "BUILD_FINISH" -Status "🔵 Biên dịch thành công"`
- Thất bại: `-Action "BUILD_FINISH" -Title "BIÊN DỊCH THẤT BẠI" -Status "🔴 Biên dịch thất bại"`

### Bước 4: Báo cáo chi tiết cho người dùng.
