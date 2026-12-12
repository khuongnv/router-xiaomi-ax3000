# 🌐 Quy Tắc Giao Tiếp Xiaomi Router LuCI API (Router API Rules)

Tài liệu này là quy chuẩn kỹ thuật bắt buộc dành cho **`router-api-specialist`**, **`web-lab-specialist`** và **`flutter-ui-specialist`** khi làm việc với API của Router Xiaomi AX3000 (RA80).

---

## 🔐 1. Bảo Mật Thông Tin Đăng Nhập (Credentials Safety)

1. **Cấm hardcode mật khẩu thật** trong bất kỳ file mã nguồn, script hay log nào.
2. **Web App (`web-app/`)**:
   - Đọc `ROUTER_HOST`, `ROUTER_USER`, `ROUTER_PASSWORD` từ biến môi trường hoặc file `web-app/.env` (đã nằm trong `.gitignore`).
   - Chỉ commit mẫu `web-app/.env.example`.
3. **Mobile App (`mobile-app/`)**:
   - Địa chỉ host lưu ở `SharedPreferences`.
   - Mật khẩu quản trị **bắt buộc** lưu bằng `FlutterSecureStorage` (Android Keystore / iOS Keychain) qua `CredentialsStore`.
   - Khi đăng xuất, xóa ngay mật khẩu khỏi Secure Storage và gọi `api.dispose()`.

---

## 🔑 2. Đồng Bộ Cơ Chế Đăng Nhập (Python & Dart)

Logic đăng nhập trong `web-app/router_client.py` và `mobile-app/lib/data/router/router_api.dart` phải luôn đồng bộ:

1. Tải `/cgi-bin/luci/web`, trích xuất `key` và `deviceId` (nếu có).
2. Gọi `/cgi-bin/luci/api/xqsystem/init_info`: nếu `newEncryptMode` bật -> dùng `SHA-256`, ngược lại dùng `SHA-1`.
3. Tạo `nonce = 0_<mac>_<unix_sec>_<rand_0_9999>` (thử với `mac` trước, fallback sang chuỗi rỗng `""` cho firmware cũ).
4. Tính `password = hash(nonce + hash(raw_password + key))`, gửi POST `application/x-www-form-urlencoded` tới `/cgi-bin/luci/api/xqsystem/login` (`username`, `password`, `logtype=2`, `nonce`).
5. Lưu `token` (`stok`) dùng cho đường dẫn `/cgi-bin/luci/;stok=<token>/api/<endpoint>`.
6. **Chống gọi login trùng lặp**:
   - Python: khóa bằng `threading.Lock`.
   - Dart: gom lời gọi đồng thời qua `_loginInFlight`.
7. **Tự động retry 1 lần** khi nhận HTTP `401`/`403` hoặc payload JSON có `"code": 401`.

---

## ⚠️ 3. An Toàn Khi Gọi Endpoint Ghi (Write APIs)

1. Các script khảo sát (`web-app/tools/probe.py`, `web-app/tools/scan.py`) **chỉ được gọi endpoint read-only (GET)**. Tuyệt đối không tự động gọi `set_*`, `reboot`, `reset` khi quét.
2. Mọi thao tác làm thay đổi trạng thái mạng trên UI (chặn thiết bị, đổi WiFi, bật/tắt WiFi, khởi động lại router) **bắt buộc có hộp thoại xác nhận** trước khi gửi lệnh.
3. Mọi lời gọi HTTP phải có timeout rõ ràng (`8s` cho login, `15s` cho API call) và xử lý lỗi mạng thân thiện bằng tiếng Việt.

---

## 🛡️ 4. An Toàn Web App Proxy & Hiển Thị

1. `web-app/server.py` mặc định chỉ bind `127.0.0.1` (local only).
2. Kiểm tra endpoint hợp lệ bằng regex nghiêm ngặt (`/api/([a-z_]+/[A-Za-z0-9_]+)`), giới hạn `Content-Length` (`64KB`), chặn path traversal bằng `os.path.commonpath`.
3. Mọi dữ liệu nhận từ router (đặc biệt tên thiết bị `devname`/`name`, SSID, MAC) phải được escape HTML (`esc()`) trước khi chèn vào DOM để chống XSS.
