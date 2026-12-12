<p align="center">
  <img src="mobile-app/assets/images/app_icon.png" width="128" height="128" alt="Mi Router AX3000 App Icon" />
</p>

<h1 align="center">⚡ Mi Router AX3000 (Zero Ads - Liquid Glass Edition)</h1>

<p align="center">
  Hệ thống quản trị và thử nghiệm tính năng <strong>Router Xiaomi AX3000 (RA80)</strong> theo phong cách giao diện <strong>Liquid Glass x Apple Music HIG</strong>, cam kết <strong>100% không quảng cáo</strong>, cấu trúc chuẩn hóa gồm 2 phần tách biệt cùng hệ thống <strong>Swarm Agent</strong> và <strong>Release Pipeline tự động</strong> kế thừa từ dự án <code>Ping</code>.
</p>

---

## 🧩 Kiến Trúc 2 Phần

1. **Phần 1 — Web App Local (`web-app/`)**:
   - Chạy trực tiếp trên máy cá nhân bằng **Python Standard Library** (không cần cài thêm package ngoài).
   - Dùng để dò API (`probe.py`, `scan.py`), kiểm tra dữ liệu thực tế và thử nghiệm các tính năng mới của router (kèm **API Console** GET/POST) **trước khi đưa lên Mobile App**.
2. **Phần 2 — Mobile App Flutter (`mobile-app/`)**:
   - Viết bằng **Flutter** hỗ trợ build đa nền tảng **Android & iOS**.
   - Giao diện Dark Mode AMOLED chuẩn **Liquid Glass**, lưu mật khẩu quản trị an toàn bằng Keystore/Keychain (`flutter_secure_storage`) và tích hợp kiểm tra cập nhật tự động qua **GitHub Releases**.

---

## ✨ Tính Năng Nổi Bật

1. **Tổng quan thời gian thực (Dashboard)**:
   - Theo dõi tốc độ Download / Upload trực tiếp cùng đỉnh tốc độ (`max`), tổng lưu lượng tải xuống / tải lên.
   - Số thiết bị đang online, tải CPU, RAM và thời gian hoạt động (Uptime).
   - Danh sách **Top băng thông** theo thời gian thực (tự động dừng polling khi chuyển tab để tiết kiệm pin).
2. **Quản lý thiết bị (Devices)**:
   - Lọc nhanh theo **Tất cả / Đang online / Đang chặn**, tìm kiếm theo tên, IP, MAC.
   - Hiển thị băng tần kết nối (`2.4G` / `5G` + % sóng hoặc `LAN`).
   - **Chặn / Bỏ chặn Internet** từng thiết bị hoặc **Bỏ chặn tất cả**, **Đổi tên thiết bị** (nhấn giữ trên Mobile hoặc nút Đổi tên trên Web) có hộp thoại xác nhận an toàn.
3. **Cấu hình WiFi (2.4 GHz & 5 GHz)**:
   - Bật / tắt từng băng tần, đổi SSID, mật khẩu, kênh phát (`0 = tự động`), băng thông, công suất phát (`min/mid/max`), chế độ ẩn SSID và theo dõi trạng thái Band Steering.
4. **Thông tin Mạng & Hệ thống (Network & System)**:
   - Chi tiết WAN, LAN, DHCP, QoS, Port Forward, DMZ, DDNS.
   - Thông tin phần cứng (Model, SN, MAC), kiểm tra bản cập nhật Firmware router, đổi tên router và khởi động lại router.
5. **API Console & Công cụ dò Endpoint (Web Lab)**:
   - Giao diện thử nghiệm gọi trực tiếp mọi endpoint LuCI (`GET` / `POST`).
   - Script `tools/probe.py` và `tools/scan.py` chỉ gọi endpoint read-only để khảo sát an toàn.
6. **Kiểm tra cập nhật ứng dụng (In-app Update via GitHub Releases)**:
   - Kết nối API `https://api.github.com/repos/khuongnv/router-xiaomi-ax3000/releases/latest` tại tab **Hệ thống** để báo phiên bản mới kèm changelog và liên kết tải cài đặt.

---

## 📂 Cấu Trúc Thư Mục Dự Án

```text
router-xiaomi-ax3000/
├── web-app/                           # Phần 1: Web App local test tính năng router
│   ├── .env.example                   # Mẫu biến môi trường (sao chép thành .env)
│   ├── router_client.py               # Client LuCI (SHA1/SHA256, token cache, thread-safe)
│   ├── server.py                      # HTTP server local (mặc định http://127.0.0.1:8088)
│   ├── static/
│   │   ├── index.html                 # Giao diện Web Lab chuẩn Liquid Glass + API Console
│   │   ├── favicon.png                # Icon & PWA assets (icon-192/512, apple-touch-icon, manifest)
│   │   └── manifest.webmanifest
│   └── tools/
│       ├── probe.py                   # Kiểm tra đăng nhập & dump nhanh endpoint read-only
│       └── scan.py                    # Quét các endpoint read-only & phát hiện API UI
│
├── mobile-app/                        # Phần 2: Mobile App Flutter (Android & iOS)
│   ├── lib/
│   │   ├── main.dart                  # Điểm khởi chạy ứng dụng
│   │   ├── core/
│   │   │   ├── theme/                 # AppColors, AppRadius, buildAppTheme() (Liquid Glass)
│   │   │   └── utils/                 # Bộ định dạng tốc độ, dung lượng, thời gian
│   │   ├── data/
│   │   │   ├── router/router_api.dart # Client LuCI đồng bộ với router_client.py
│   │   │   ├── storage/               # CredentialsStore (FlutterSecureStorage)
│   │   │   └── update/                # UpdateService (GitHub Releases API)
│   │   └── ui/
│   │       ├── widgets/               # GlassCard, StatCard, FloatingGlassNavBar, feedback
│   │       └── screens/               # Login, HomeShell, Dashboard, Devices, Wifi, System
│   ├── android/                       # Cấu hình build Android
│   ├── ios/                           # Cấu hình build iOS (Local Networking & ATS)
│   ├── test/                          # Unit tests
│   └── pubspec.yaml                   # Khai báo dependencies & phiên bản (SemVer)
│
├── .agents/                           # Hệ thống Swarm Agent, Skills, Rules & Scripts
│   ├── rules/                         # router-api-rules.md, ui-ux-liquid-glass.md
│   ├── scripts/                       # send_telegram.ps1, send_telegram.py
│   └── skills/                        # deploy-app, flutter-build, router-swarm, swarm-dispatch, ...
│
├── docs/                              # Tài liệu kỹ thuật, quy tắc & nhật ký truy vết
│   ├── rules/                         # Kiến trúc, Router API, UI/UX, Git/Release, Telegram
│   ├── logs/                          # Nhật ký thực thi tác vụ (init_log.ps1)
│   ├── plans/                         # Kế hoạch triển khai (/plan)
│   ├── processes/                     # Nhật ký thực thi (/process)
│   ├── fixes/                         # Nhật ký vá lỗi (/fix)
│   ├── history/                       # Lịch sử tổng hợp (/history)
│   └── .telegram.example              # Mẫu cấu hình Telegram Bot
│
├── .github/workflows/release.yml      # CI/CD tự động test & build Android APK + iOS IPA
├── AGENTS.md                          # Sổ tay điều phối Swarm Agent toàn dự án
└── README.md                          # Tài liệu tổng quan dự án
```

---

## 🧪 Phần 1: Hướng Dẫn Chạy Web App Local (`web-app/`)

Yêu cầu: **Python 3.10+** (không cần cài thêm thư viện ngoài) và máy tính đang kết nối cùng mạng WiFi/LAN với router Xiaomi AX3000.

1. Tạo file cấu hình môi trường từ mẫu:
   ```powershell
   Copy-Item web-app\.env.example web-app\.env
   ```
   Mở `web-app/.env` và điền `ROUTER_HOST` (mặc định `http://192.168.31.1`) cùng `ROUTER_PASSWORD` (file `.env` đã nằm trong `.gitignore`).

2. Khởi chạy Web App local:
   ```powershell
   python web-app/server.py
   ```
   Mở trình duyệt tại: **http://127.0.0.1:8088** (hỗ trợ tham số `--port 9000` nếu muốn đổi cổng).

3. Các công cụ khảo sát router (chỉ đọc — an toàn):
   ```powershell
   # Kiểm tra nhanh đăng nhập và 3 API chính
   python web-app/tools/probe.py

   # Quét toàn bộ endpoint read-only và liệt kê API UI
   python web-app/tools/scan.py --json scan_result.json
   ```

---

## 📱 Phần 2: Hướng Dẫn Chạy & Build Mobile App Flutter (`mobile-app/`)

Yêu cầu: **Flutter SDK (stable)**, JDK 17 (cho Android) và Xcode trên macOS (cho iOS).

```powershell
cd mobile-app
flutter pub get
flutter analyze
flutter test
```

### Build Android
```powershell
# Chạy debug trên máy thật / emulator
flutter run

# Build APK phát hành
flutter build apk --release
# Output: mobile-app/build/app/outputs/flutter-apk/app-release.apk
```

### Build iOS (trên macOS có Xcode)
```bash
flutter build ios --release --no-codesign
# Hoặc mở mobile-app/ios/Runner.xcworkspace bằng Xcode để ký & chạy trên iPhone
```

> **Lưu ý mạng cục bộ:** Android đã bật `usesCleartextTraffic="true"` và iOS đã khai báo `NSAllowsLocalNetworking` + `NSLocalNetworkUsageDescription` trong `Info.plist` để cho phép kết nối HTTP cục bộ tới router (ví dụ `http://192.168.31.1`).

---

## 🎨 Chuẩn UI/UX Liquid Glass

Kế thừa chuẩn thiết kế từ dự án `Ping` (chi tiết tại [docs/rules/rule_ui_ux_liquid_glass.md](docs/rules/rule_ui_ux_liquid_glass.md)):
- Nền AMOLED đen tuyền `#000000` kết hợp màu nhấn Mi Orange `#FF6900`.
- Thẻ kính lỏng `GlassCard` bán trong suốt `#1C1C1E` với viền phản quang `0.75dp Luminous Rim`, bo góc `22dp`.
- Thanh điều hướng đáy nổi `FloatingGlassNavBar` dạng viên thuốc kính mờ (`BackdropFilter`), con trượt Capsule Pill chuyển động đàn hồi (`Curves.easeOutBack`).
- **Zero Ads 100%**.

---

## 🤖 Hệ Thống Swarm Agent & Skills

Dự án áp dụng mô hình **5 Swarm Agent** ([AGENTS.md](AGENTS.md)) và bộ skill chuẩn hóa từ dự án `Ping` trong [`.agents/skills/`](.agents/skills/):
- `router-swarm` & `swarm-dispatch`: Điều phối 5 agent (`lead-architect`, `router-api-specialist`, `web-lab-specialist`, `flutter-ui-specialist`, `qa-release-specialist`) và khởi tạo log bắt buộc tại `docs/logs/`.
- `plan-docs` / `process-log` / `fix-log` / `archive-history`: Chu trình lập kế hoạch, thực thi, vá lỗi và đóng gói lịch sử trong `docs/`.
- `flutter-build`: Kiểm tra cú pháp Python (`web-app`) + `flutter analyze` / `flutter test` / `flutter build` (`mobile-app`).
- `issue-start` / `issue-finish` / `git-sync`: Quản lý nhánh Git và chuẩn Conventional Commits tiếng Việt.
- `deploy-app`: Tự động nâng phiên bản, tạo tag và phát hành lên GitHub Releases.
- `telegram-notify`: Gửi thông báo tiến độ tiếng Việt về Telegram (sao chép `docs/.telegram.example` thành `docs/.telegram` để kích hoạt).

---

## 🛠️ Hướng Dẫn Phát Hành Bản Cập Nhật Mới (Release)

Quy trình phát hành học tập và kế thừa từ dự án `Ping`:

### Cách 1: Dùng script tự động `deploy.ps1` (Khuyến nghị)
```powershell
# Phát hành bản vá lỗi (1.0.0+1 -> 1.0.1+2)
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 `
    -BumpType patch `
    -ReleaseTitle "Vá lỗi và cải thiện độ ổn định"

# Phát hành bản tính năng mới (1.0.0+1 -> 1.1.0+2)
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 `
    -BumpType minor `
    -ReleaseTitle "Bổ sung tính năng mới"

# Chạy thử không ghi file / không push
powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 -BumpType patch -DryRun -SkipTest
```

### Cách 2: Tạo Git Tag thủ công
```bash
# Sau khi đã nâng version trong mobile-app/pubspec.yaml và commit:
git tag v1.0.1
git push origin v1.0.1
```

### Tự động hóa qua GitHub Actions (`.github/workflows/release.yml`)
Khi tag `v*` được đẩy lên `https://github.com/khuongnv/router-xiaomi-ax3000`:
1. Job `verify`: Kiểm tra cú pháp Python (`web-app/`) và chạy `flutter analyze` + `flutter test` (`mobile-app/`).
2. Job `build-android`: Biên dịch **Android Release APK** (`MiRouter-vX.Y.Z.apk`).
3. Job `build-ios`: Biên dịch **iOS unsigned IPA** (`MiRouter-vX.Y.Z-ios-unsigned.ipa`) trên `macos-latest`.
4. Job `release`: Tự động tạo bản **GitHub Release** kèm release notes và đính kèm toàn bộ artifacts.
5. Người dùng mở ứng dụng -> tab **Hệ thống** -> bấm **Kiểm tra** để cập nhật bản mới.
