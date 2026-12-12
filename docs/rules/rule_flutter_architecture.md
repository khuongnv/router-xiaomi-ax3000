# 🏛️ QUY TẮC KIẾN TRÚC DỰ ÁN (WEB LAB + FLUTTER MOBILE APP)
## Dự án: Mi Router AX3000 (`com.khuongnv.mirouter`)

---

## 1. TỔNG QUAN HAI PHẦN DỰ ÁN

```text
router-xiaomi-ax3000/
├── web-app/                  # Phần 1: Web App local test API & tính năng router
│   ├── router_client.py      # LuCI client (SHA1/SHA256, token cache, thread-safe)
│   ├── server.py             # HTTP proxy local (127.0.0.1:8088, stdlib only)
│   ├── static/index.html     # Giao diện Web Lab chuẩn Liquid Glass + API Console
│   ├── tools/probe.py        # Kiểm tra đăng nhập & dump nhanh read-only API
│   └── tools/scan.py         # Quét danh sách endpoint read-only trên router
│
└── mobile-app/               # Phần 2: Mobile App Flutter (Android & iOS)
    ├── lib/
    │   ├── core/theme/       # AppColors, AppRadius, buildAppTheme() (Liquid Glass)
    │   ├── core/utils/       # formatSpeed, formatBytes, formatDuration
    │   ├── data/router/      # RouterApi (đồng bộ 1-1 với router_client.py)
    │   ├── data/storage/     # CredentialsStore (FlutterSecureStorage + migrate)
    │   ├── data/update/      # UpdateService (GitHub Releases API)
    │   ├── ui/widgets/       # GlassCard, StatCard, FloatingGlassNavBar, feedback
    │   └── ui/screens/       # Login, HomeShell, Dashboard, Devices, Wifi, System
    ├── android/              # Cấu hình Android (cleartext local HTTP)
    ├── ios/                  # Cấu hình iOS (NSAllowsLocalNetworking + Local Network usage)
    └── test/                 # Unit tests
```

---

## 2. NGUYÊN TẮC BẮT BUỘC KHI VIẾT CODE

1. **Web Lab trước -> Mobile App sau**: Mọi endpoint mới của Xiaomi AX3000 nên được xác minh payload thực tế qua `web-app/tools/scan.py` hoặc API Console trên `web-app` trước khi code UI trên Flutter.
2. **Không dùng biến toàn cục cho API client**: Truyền `RouterApi` qua constructor vào `HomeShell` và các screen, gọi `api.dispose()` khi đăng xuất.
3. **Quản lý vòng đời tài nguyên chặt chẽ**:
   - Mọi `Timer` (polling Dashboard), `TextEditingController` phải được `cancel()` / `dispose()` trong `dispose()`.
   - Kiểm tra `if (mounted)` trước mọi `setState()` và `ScaffoldMessenger` sau `await`.
   - Ngăn chồng lệnh polling (`if (_loading) return;`).
4. **Đa nền tảng Android & iOS**:
   - Không viết logic phụ thuộc riêng một hệ điều hành ở tầng UI mà không có fallback.
   - Đảm bảo `SafeArea` chuẩn cho notch / Dynamic Island / home indicator trên iOS và gesture bar trên Android.
5. **Cam kết Zero Ads**: 100% không tích hợp SDK quảng cáo hay tracking.
