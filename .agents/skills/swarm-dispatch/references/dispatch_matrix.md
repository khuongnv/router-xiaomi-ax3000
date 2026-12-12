# 📋 Ma Trận Phân Bổ & Điều Phối Swarm Agent (Dispatch Matrix)

| Lĩnh Vực / Loại Nhiệm Vụ | Agent Chủ Trì | Agent Phối Hợp | Tệp Tin & Thư Mục Trọng Tâm |
| :--- | :--- | :--- | :--- |
| **Giao thức LuCI & Xác thực SHA1/SHA256** | `router-api-specialist` | `qa-release-specialist` | `web-app/router_client.py`<br>`mobile-app/lib/data/router/router_api.dart` |
| **Khảo sát Endpoint Router (Read-only)** | `router-api-specialist` | `web-lab-specialist` | `web-app/tools/probe.py`<br>`web-app/tools/scan.py` |
| **Local Web App & API Console** | `web-lab-specialist` | `router-api-specialist` | `web-app/server.py`<br>`web-app/static/index.html` |
| **Theme Liquid Glass & Shared Widgets** | `flutter-ui-specialist` | `lead-architect` | `mobile-app/lib/core/theme/*`<br>`mobile-app/lib/ui/widgets/*` |
| **Màn Hình Flutter (Dashboard, Devices, WiFi, System)** | `flutter-ui-specialist` | `router-api-specialist` | `mobile-app/lib/ui/screens/*` |
| **Bảo mật Lưu trữ & Cập nhật OTA GitHub** | `router-api-specialist` | `qa-release-specialist` | `mobile-app/lib/data/storage/*`<br>`mobile-app/lib/data/update/*` |
| **Cấu hình Android / iOS & CI/CD Release** | `qa-release-specialist` | `lead-architect` | `mobile-app/pubspec.yaml`<br>`mobile-app/android/`, `mobile-app/ios/`<br>`.github/workflows/release.yml` |
| **Kiến trúc & Đồng bộ Web - Mobile** | `lead-architect` | Toàn bộ Swarm | `AGENTS.md`, `docs/`, `.agents/` |
