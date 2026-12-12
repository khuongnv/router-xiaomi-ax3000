# 🌐 QUY TẮC GIAO TIẾP XIAOMI ROUTER LUCI API
## Dự án: Mi Router AX3000 (RA80)

> Chi tiết kỹ thuật đầy đủ đồng bộ với `.agents/rules/router-api-rules.md`.

1. **Không hardcode mật khẩu**: `web-app` dùng `web-app/.env` (bị ignore bởi Git); `mobile-app` dùng `FlutterSecureStorage` (Android Keystore / iOS Keychain).
2. **Xác thực LuCI đồng bộ Python & Dart**:
   - Tự phát hiện `newEncryptMode` qua `/cgi-bin/luci/api/xqsystem/init_info` (SHA-256 vs SHA-1).
   - Thử `nonce` có `deviceId` (MAC) trước, fallback sang chuỗi rỗng cho firmware cũ.
   - Gom request đăng nhập đồng thời (`threading.Lock` trên Python, `_loginInFlight` trên Dart) và retry 1 lần khi nhận `401/403`.
3. **An toàn khi thao tác router thật**:
   - Công cụ quét (`probe.py`, `scan.py`) chỉ gọi GET read-only.
   - Mọi thao tác ghi (chặn thiết bị, lưu WiFi, tắt/bật WiFi, khởi động lại router) phải có xác nhận từ người dùng.
4. **An toàn Web Lab**:
   - Mặc định chỉ bind `127.0.0.1`, kiểm tra đường dẫn tĩnh bằng `os.path.commonpath`, escape HTML mọi chuỗi trả về từ router để chống XSS.
