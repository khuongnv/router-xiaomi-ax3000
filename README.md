<p align="center">
  <img src="mobile/assets/images/app_icon.png" width="128" height="128" alt="Mi Wi-Fi Guard — AX3000 Wi-Fi Manager Icon" style="border-radius: 26px;" />
</p>

<h1 align="center">Mi Wi-Fi Guard — AX3000 Wi-Fi Manager</h1>

<p align="center">
  Hệ thống quản lý thiết bị Wi-Fi 24/7 dành cho <strong>Router Xiaomi AX3000 (RA80)</strong> — chạy Backend <strong>FastAPI + SQLite DB-First</strong> trên máy chủ nội bộ (Mac M1 Pro / Linux), truy cập từ xa an toàn qua <strong>HTTPS (Tailscale Funnel)</strong>, kèm <strong>Web PWA (React)</strong> và <strong>Ứng dụng Mobile Native Flutter (Android &amp; iOS)</strong> hỗ trợ khóa <strong>Face ID / Vân tay</strong> &amp; <strong>tự cập nhật OTA qua GitHub Releases</strong>.
</p>

<p align="center">
  <a href="https://github.com/khuongnv/router-xiaomi-ax3000/releases/latest">
    <img src="https://img.shields.io/github/v/release/khuongnv/router-xiaomi-ax3000?color=FF6900&label=Release" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/Flutter-Android%20%26%20iOS-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Backend-FastAPI%20%2B%20SQLite-009688?logo=fastapi&logoColor=white" alt="FastAPI" />
  <img src="https://img.shields.io/badge/Frontend-React%20PWA-61DAFB?logo=react&logoColor=black" alt="React PWA" />
  <img src="https://img.shields.io/badge/Ads-100%25%20Zero%20Ads-34C759" alt="Zero Ads" />
</p>

---

## 🧭 Kiến Trúc Tổng Thể (v2.0)

Thay vì để điện thoại gọi trực tiếp vào Router (chỉ dùng được trong LAN và không lưu lịch sử 24/7), kiến trúc v2 đặt một **Backend 24/7** chạy thường trực trong mạng LAN làm trung tâm lưu trữ SQLite, tự động giám sát/hết hạn quyền truy cập và phơi ra ngoài an toàn qua HTTPS:

```mermaid
flowchart LR
    Mobile["📱 Mi Wi-Fi Guard<br/>(Flutter Native • Face ID / Vân tay)"] -->|HTTPS / JWT| Funnel["🔒 Tailscale Funnel<br/>(Public HTTPS + Let's Encrypt)"]
    Web["🌐 Web PWA<br/>(React + Vite Liquid Glass)"] -->|HTTPS / JWT| Funnel
    Funnel --> Backend["🖥️ Mac M1 Pro (24/7 launchd)<br/>FastAPI + SQLite WAL + Poller"]
    Backend -->|LuCI SHA1/SHA256 LAN| Router["📡 Xiaomi Router AX3000 (RA80)<br/>192.168.31.1"]
    GH["🚀 GitHub Releases"] -.->|In-App OTA Self-Update| Mobile
```

---

## ✨ Tính Năng Nổi Bật

### 1. Quản Lý Thiết Bị Hướng Whitelist & SQLite DB-First
- **Phản hồi tức thì (DB-First)**: Tải danh sách thiết bị từ SQLite ngay lập tức (~50–70ms), sau đó tự động đối soát ngầm với Router; chỉ hiện cảnh báo sai lệch (drift) khi DB và Router khác nhau kèm 1 chạm **Đẩy DB → Router** hoặc **Theo Router**.
- **Phân tách rõ 3 mục**: `Quản lý` (thiết bị đã định danh), `Hàng chờ` (MAC lạ mới quét được từ Router), và `Nhật ký` (lưu toàn bộ lịch sử thao tác quản trị).
- **Whitelist hẹn giờ tự động chặn 24/7**: Cho phép thiết bị khách hoặc trẻ em truy cập Wi-Fi theo thời hạn (`30 phút`, `1 tiếng`, `2 tiếng`, `4 tiếng`, hoặc tùy chỉnh + gia hạn). Đồng hồ đếm ngược từng giây trên giao diện; backend chạy 24/7 tự động thu hồi quyền và chặn trên Router ngay khi về `00:00:00` kể cả khi tắt điện thoại.
- **Định danh & Ghi chú lâu dài**: Đổi tên thân thiện, ghi chú thiết bị, theo dõi lịch sử Online/Offline và tổng thời gian sử dụng 24/7; hỗ trợ xóa mềm và khôi phục thiết bị đã xóa.

### 2. Ghép Nối Nhanh Kết Hợp Mã QR Wi-Fi
- Bấm **Ghép nối + QR** để tạm mở cổng Whitelist trong 5 phút và hiển thị ngay mã QR Wi-Fi (tạo offline 100%) cho máy mới quét kết nối.
- Tự động dò thiết bị mới theo chu kỳ an toàn (chống quá tải CPU Router AX3000), cho phép bấm duyệt nhanh **Cho phép 2g** hoặc **Quản lý** và bấm **Khóa Whitelist ngay** khi xong.

### 3. Quản Lý & Chia Sẻ Wi-Fi (2.4 GHz & 5 GHz)
- Tạo mã **QR Wi-Fi offline** chuẩn ZXing, chạm để phóng to toàn màn hình cho khách quét, tự gộp hiển thị khi Router bật Band Steering (`bsd=1`).
- Sao chép mật khẩu 1 chạm, bật/tắt sóng, đổi tên SSID/mật khẩu và mục **Cài đặt nâng cao** gập gọn (kênh phát, công suất xuyên tường/tiêu chuẩn/tiết kiệm, ẩn SSID).

### 4. Ứng Dụng Mobile Native 100% (`mobile/` — Mi Wi-Fi Guard)
- **Khóa Face ID / Vân tay (`local_auth`)**: Tự động khóa theo chuẩn ứng dụng ngân hàng mỗi khi mở app và khi quay lại từ nền `≥ 15 giây` (có thể bật/tắt trong menu `⋯`).
- **Giao diện Liquid Glass AMOLED**: Nền đen tuyền `#000000`, điểm nhấn Mi Orange `#FF6900`, tối ưu 2 tab (`Thiết bị` & `Wi-Fi`), gộp icon trạng thái bên trái để tên thiết bị dài hiển thị trọn 2 dòng không bị cắt `...`, rung phản hồi (`HapticFeedback`).
- **Tự cập nhật & cài đặt In-App OTA (GitHub Releases)**: Tự kiểm tra bản mới, tự chọn gói APK đúng kiến trúc CPU (`arm64-v8a` / universal), tải streaming có thanh tiến độ MB/% và mở thẳng trình cài đặt hệ thống qua `FileProvider` với chữ ký Release Keystore cố định.
- **100% Zero Ads & Bảo mật**: Không chứa bất kỳ SDK quảng cáo nào; JWT Refresh Token xoay vòng được lưu trong Android Keystore / iOS Keychain (`flutter_secure_storage`).

---

## 📥 Tải & Cài Đặt Ứng Dụng Mobile

Tải trực tiếp bản phát hành mới nhất tại **[GitHub Releases](https://github.com/khuongnv/router-xiaomi-ax3000/releases/latest)**:

| Nền tảng | Tệp phát hành | Ghi chú |
| :--- | :--- | :--- |
| **Android (Khuyên dùng)** | `MiWifiGuard-vX.Y.Z-arm64-v8a.apk` | Gọn nhẹ (~20 MB), phù hợp hầu hết điện thoại Android hiện đại |
| **Android (Universal)** | `MiWifiGuard-vX.Y.Z.apk` | Tương thích mọi kiến trúc CPU (`arm64`, `armeabi-v7a`, `x86_64`) |
| **iOS** | `MiWifiGuard-vX.Y.Z-ios-unsigned.ipa` | Bản unsigned IPA (ký bằng Xcode / AltStore / Sideloadly) |

> **Tự cập nhật OTA**: Chỉ cần cài bản Signed Release APK trên Android một lần. Các phiên bản sau chỉ cần bấm banner **Cập nhật** (hoặc `⋯ → Kiểm tra cập nhật`) ngay trong app để tải và cài đè tự động.

---

## 📂 Cấu Trúc Thư Mục Dự Án

```text
router-xiaomi-ax3000/
├── backend/                           # Backend 24/7 (FastAPI + SQLite WAL + Background Poller)
│   ├── app/
│   │   ├── main.py                    # Khởi tạo FastAPI, lifespan poller & serve Frontend SPA
│   │   ├── config.py                  # Cấu hình môi trường (.env)
│   │   ├── db/                        # SQLite schema & repositories (devices, events, operation_logs)
│   │   ├── routers/                   # auth, devices (DB-first/sync/rescan/reconcile/pairing), wifi, dashboard, system
│   │   └── services/                  # router_client (LuCI), device_service, auth_service, poller
│   ├── deploy/                        # Script triển khai 1 lệnh lên Mac M1 Pro (launchd + Tailscale)
│   ├── tests/                         # Bộ kiểm thử tự động pytest
│   └── .env.example                   # Mẫu biến môi trường (không commit .env thật)
│
├── frontend/                          # Web PWA (React 19 + Vite + TypeScript — Liquid Glass)
│   ├── public/                        # manifest.webmanifest, sw.js, PWA icons
│   └── src/                           # api.ts, pages/ (Devices, Wifi, Login), components/ (QR, Pairing, Modals)
│
├── mobile/                            # Ứng dụng Mobile Native Flutter (Mi Wi-Fi Guard v2.0+)
│   ├── assets/images/app_icon.png     # Icon AX3000 Wi-Fi Manager 1024×1024 full-bleed
│   ├── lib/
│   │   ├── main.dart                  # Lifecycle observer tự khóa Face ID / Vân tay
│   │   ├── core/                      # Liquid Glass theme tokens & formatters (countdown, Wi-Fi QR)
│   │   ├── data/                      # api/backend_api.dart, models/, security/biometric_service.dart, update/update_service.dart
│   │   └── ui/                        # screens/ (Devices, Wifi, Login, BiometricLock), widgets/ (PairingQR, UpdateSheet, HistorySheet)
│   ├── android/                       # FlutterFragmentActivity, FileProvider OTA, Adaptive Icon, Release Signing
│   ├── ios/                           # NSFaceIDUsageDescription, AppIcon.appiconset (15 kích thước)
│   └── test/                          # Unit & Widget tests
│
├── web-app/                           # [Legacy v1] Web Lab Python stdlib dò API LuCI nội bộ (probe.py, scan.py)
├── mobile-app/                        # [Legacy v1] Ứng dụng Flutter LAN-trực-tiếp phiên bản 1.x
├── .github/workflows/release.yml      # CI/CD tự động test Backend+Flutter & xuất bản Signed APK + iOS IPA
├── .agents/                           # Hệ thống Swarm Agent, Rules & Skills tự động hóa
├── docs/                              # Tài liệu kỹ thuật, quy tắc & nhật ký thực thi (docs/logs/)
└── AGENTS.md                          # Sổ tay kỹ thuật & quy chuẩn phối hợp dự án
```

---

## 🚀 Hướng Dẫn Cài Đặt & Phát Triển

### 1. Chạy Backend cục bộ (`backend/`)
Yêu cầu: **Python 3.10+** (khuyến nghị 3.11+) trong cùng mạng LAN với Router Xiaomi AX3000.

```bash
cd backend
cp .env.example .env
# Điền ROUTER_HOST, ROUTER_PASSWORD, JWT_SECRET_KEY, ADMIN_PASSWORD vào backend/.env

python -m venv .venv
# Windows: .venv\Scripts\activate   |   macOS/Linux: source .venv/bin/activate
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8088 --reload

# Chạy kiểm thử backend
pytest tests -v
```

### 2. Chạy Frontend Web PWA (`frontend/`)
Yêu cầu: **Node.js 20+**.

```bash
cd frontend
npm install
npm run dev      # Dev server (proxy /api -> http://127.0.0.1:8088)
npm run build    # Xuất bundle tĩnh vào frontend/dist/ để Backend tự phục vụ
```

### 3. Triển khai 24/7 lên Mac M1 Pro + Public HTTPS (Tailscale Funnel)
Script triển khai tự động build `frontend/`, đóng gói `backend/` + `frontend/dist/`, tải lên Mac qua SSH/SFTP và cài dịch vụ `launchd` tự khởi động lại 24/7:

```bash
# Đặt mật khẩu SSH qua biến môi trường (hoặc dùng SSH key)
export MAC_PASSWORD="your-mac-ssh-password"
python backend/deploy/deploy_mac.py --host 100.111.29.5 --user khuongnv --sync-router-env
```

Kích hoạt Public HTTPS (có sẵn chứng chỉ Let's Encrypt tự gia hạn, dùng được từ 4G/5G mà không cần bật VPN trên điện thoại):

```bash
# Chạy một lần trên máy Mac M1 Pro sau khi bật Funnel trong Tailscale Admin Console
tailscale funnel --bg 8088
```

### 4. Chạy & Build Ứng Dụng Mobile Flutter (`mobile/`)
Yêu cầu: **Flutter SDK (stable)**, **JDK 17** (Android) và **Xcode** trên macOS (iOS).

```bash
cd mobile
flutter pub get
flutter analyze --no-fatal-infos
flutter test
```

- **Build Android Release APK** (để ký bằng Release Keystore cố định tương thích OTA, sao chép `mobile/android/key.properties.example` thành `mobile/android/key.properties` và đặt file `upload-keystore.jks` vào `mobile/android/app/`):
  ```bash
  flutter build apk --release --split-per-abi
  # Output: mobile/build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
  ```
- **Build iOS (trên macOS có Xcode)**:
  ```bash
  flutter build ios --release --no-codesign
  # Hoặc mở mobile/ios/Runner.xcworkspace bằng Xcode để ký & cài trực tiếp lên iPhone
  ```

---

## 🔄 Quy Trình Phát Hành Tự Động (CI/CD & OTA)

Dự án tích hợp GitHub Actions tại [`.github/workflows/release.yml`](.github/workflows/release.yml). Để phát hành bản cập nhật mới cho toàn bộ thiết bị đang cài app:

1. Tăng số phiên bản SemVer trong `mobile/pubspec.yaml` (ví dụ `2.0.0+2` → `2.0.1+3`).
2. Commit thay đổi và đẩy Git Tag `vX.Y.Z`:
   ```bash
   git tag -a v2.0.1 -m "Release Mi Wi-Fi Guard v2.0.1"
   git push origin main
   git push origin v2.0.1
   ```
3. GitHub Actions tự động thực hiện 4 bước:
   - `verify`: Kiểm tra `web-app/` (`py_compile`), chạy `pytest backend/tests`, `flutter analyze` & `flutter test` (`mobile/`).
   - `build-android`: Giải mã Release Keystore từ GitHub Secrets (`ANDROID_KEYSTORE_BASE64`, `ANDROID_STORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`), biên dịch APK universal + `arm64-v8a` và **xác minh chữ ký không phải debug cert**.
   - `build-ios`: Biên dịch `MiWifiGuard-vX.Y.Z-ios-unsigned.ipa` trên `macos-latest`.
   - `release`: Xuất bản GitHub Release mới kèm toàn bộ artifacts. Ứng dụng trên điện thoại sẽ tự phát hiện bản mới và cho phép cập nhật 1 chạm.

---

## 🧪 Công Cụ Dò API Router Legacy (`web-app/`)

Thư mục `web-app/` (Python Standard Library thuần, không cần `pip install`) vẫn được giữ nguyên để thử nghiệm nhanh endpoint LuCI trực tiếp trong LAN khi cần khảo sát firmware router mới:

```bash
cp web-app/.env.example web-app/.env
python web-app/server.py            # Mở Web Lab tại http://127.0.0.1:8088
python web-app/tools/probe.py       # Kiểm tra đăng nhập & dump nhanh API read-only
python web-app/tools/scan.py        # Quét danh sách endpoint hỗ trợ trên Router
```

---

## 🔒 Bảo Mật & Quy Chuẩn Dự Án

- **Không bao giờ commit bí mật**: Mọi tệp `.env`, `key.properties`, `*.jks`, `backend/data/*.db`, `docs/.telegram` đều đã được chặn trong `.gitignore`.
- **Xác thực nhiều lớp**: Đăng nhập PBKDF2-SHA256 + JWT Access/Refresh Rotation, khóa ứng dụng cục bộ bằng Face ID / Vân tay, truyền tải mã hóa HTTPS.
- **Tài liệu & Truy vết**: Toàn bộ kế hoạch, quy chuẩn kiến trúc và nhật ký thực thi được lưu tại [`docs/`](docs/) và [`AGENTS.md`](AGENTS.md).
