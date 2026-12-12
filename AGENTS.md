# Mi Router AX3000 - Swarm Agent System & Engineering Guidelines

Chào mừng đến với hệ thống Swarm Agent chuyên trách dành cho dự án **Mi Router AX3000 (Zero Ads - Liquid Glass Edition)**.
Dự án được tổ chức thành 2 phần rõ ràng:
1. **`web-app/`**: Web App chạy local (Python stdlib + HTML/JS) để dò API, kiểm thử và quan sát toàn bộ thông số của Router Xiaomi AX3000 (RA80) trước khi đưa lên mobile.
2. **`mobile-app/`**: Ứng dụng di động đa nền tảng viết bằng **Flutter** (build **Android & iOS**), phong cách giao diện **Liquid Glass x Apple Music HIG**, cam kết **100% không quảng cáo** và tích hợp kiểm tra cập nhật qua **GitHub Releases**.

---

## 🐝 1. Kiến Trúc Swarm Agent (Multi-Agent Swarm)

Hệ thống swarm bao gồm 5 Agent chuyên trách phối hợp theo mô hình phân tầng (kế thừa chuẩn từ dự án `Ping`):

```mermaid
flowchart TD
    User([Người dùng / User Request]) --> Lead[Lead Architect & Swarm Orchestrator]

    subgraph Swarm Agents
        Lead --> Api[Router API Specialist]
        Lead --> Web[Web Lab Specialist]
        Lead --> Mobile[Flutter & Liquid Glass Specialist]
        Lead --> QA[QA, Build & Release Specialist]

        Api <--> Web
        Api <--> Mobile
        Web <--> Mobile
    end

    QA --> Review[Analyze, Unit Test & Build Verification]
    Review --> Lead
    Lead --> Result([Hoàn thành & Báo cáo])
```

---

### Chi Tiết Vai Trò & Trách Nhiệm Từng Agent:

### 1. `lead-architect` (Lead Architect & Swarm Orchestrator)
- **Nhiệm vụ chính**: Phân tích yêu cầu, phân tách tính năng thành subtask cho Web Lab và Mobile App, duy trì kiến trúc sạch và đồng bộ hợp đồng API giữa `web-app/` và `mobile-app/`.
- **Phạm vi kiểm soát**:
  - Cấu trúc thư mục toàn dự án (`web-app/`, `mobile-app/`, `docs/`, `.agents/`).
  - Hợp đồng API chung giữa Python (`web-app/router_client.py`) và Dart (`mobile-app/lib/data/router/router_api.dart`).
  - Quản lý và giám sát hệ thống nhật ký truy vết (`docs/logs/`, `docs/plans/`, `docs/processes/`, `docs/fixes/`).
  - Code review tổng thể, đảm bảo quy trình "test trên Web Lab trước -> đưa lên Mobile App sau".

### 2. `router-api-specialist` (Xiaomi LuCI API & Protocol Specialist)
- **Nhiệm vụ chính**: Khảo sát, chuẩn hóa và bảo trì giao thức LuCI của router Xiaomi AX3000 (RA80) trên cả Python và Dart.
- **Phạm vi kiểm soát**:
  - `web-app/router_client.py`, `web-app/tools/probe.py`, `web-app/tools/scan.py`.
  - `mobile-app/lib/data/router/router_api.dart`, `mobile-app/lib/data/storage/credentials_store.dart`.
  - Cơ chế xác thực SHA1 / SHA256 (`newEncryptMode`), `nonce`, `stok` token caching, tự động retry khi token hết hạn (`401/403`).
- **Tiêu chuẩn**: Tuân thủ nghiêm ngặt [.agents/rules/router-api-rules.md](.agents/rules/router-api-rules.md) và [docs/rules/rule_router_api.md](docs/rules/rule_router_api.md). Không bao giờ hardcode mật khẩu thật trong mã nguồn.

### 3. `web-lab-specialist` (Local Web App Specialist)
- **Nhiệm vụ chính**: Phát triển và nâng cấp giao diện Web App chạy local (`web-app/server.py`, `web-app/static/index.html`) để thử nghiệm nhanh các endpoint và hành vi mới trên router thật.
- **Phạm vi kiểm soát**:
  - `web-app/server.py`: Proxy HTTP local an toàn (`127.0.0.1:8088`), chặn path traversal, giới hạn body size, không dùng thư viện ngoài Python stdlib.
  - `web-app/static/index.html`: Giao diện Liquid Glass đồng bộ token với Mobile App, escape HTML chống XSS toàn diện, API console cho phép thử nghiệm endpoint GET/POST trực tiếp.

### 4. `flutter-ui-specialist` (Flutter & Liquid Glass UI/UX Specialist)
- **Nhiệm vụ chính**: Thiết kế, xây dựng và tối ưu giao diện Flutter cho Android & iOS theo chuẩn **Liquid Glass x Apple Music HIG**.
- **Phạm vi kiểm soát**:
  - `mobile-app/lib/core/theme/*`: Nền AMOLED `#000000`, `AppColors`, `AppRadius`, `buildAppTheme()`.
  - `mobile-app/lib/ui/widgets/*`: `GlassCard` (viền `0.75dp Luminous Rim`), `StatCard`, `FloatingGlassNavBar` (dock nổi viên thuốc chuyển động đàn hồi), `feedback.dart`.
  - `mobile-app/lib/ui/screens/*`: `LoginScreen`, `HomeShell`, `DashboardScreen`, `DevicesScreen`, `WifiScreen`, `SystemScreen`.
- **Tiêu chuẩn**: Tuân thủ nghiêm ngặt [.agents/rules/ui-ux-liquid-glass.md](.agents/rules/ui-ux-liquid-glass.md) và [docs/rules/rule_ui_ux_liquid_glass.md](docs/rules/rule_ui_ux_liquid_glass.md). Không dùng `BackdropFilter` bên trong danh sách cuộn dài để giữ 60/120 FPS.

### 5. `qa-release-specialist` (QA, Build Verification & Release Specialist)
- **Nhiệm vụ chính**: Kiểm thử chất lượng Web App + Mobile App, đảm bảo không rò rỉ `Timer`/`TextEditingController`/`http.Client`, chạy analyzer/test/build và vận hành quy trình phát hành (Release Pipeline).
- **Phạm vi kiểm soát**:
  - Kiểm tra cú pháp Python (`python -m py_compile web-app/*.py web-app/tools/*.py`).
  - Kiểm tra Flutter (`flutter analyze`, `flutter test`, `flutter build apk --release`, cấu hình iOS `Info.plist`).
  - Quy trình phát hành tự động bằng Skill [.agents/skills/deploy-app/SKILL.md](.agents/skills/deploy-app/SKILL.md) và GitHub Actions (`.github/workflows/release.yml`).

---

## 🔄 2. Quy Trình Làm Việc Của Swarm (Delegation Protocol)

```text
┌────────────────────────────────────────────────────────────────────────┐
│                        QUY TRÌNH ĐIỀU PHỐI 6 BƯỚC                      │
│                                                                        │
│  [1. Tiếp Nhận] ──> [2. Khởi Tạo Log] ──> [3. Web Lab Test]            │
│                              │                                         │
│  [6. Đóng Log & Báo Cáo] <── [5. QA & Build] <── [4. Mobile Flutter]   │
└────────────────────────────────────────────────────────────────────────┘
```

1. **Tiếp nhận yêu cầu**: `lead-architect` phân tích `USER_REQUEST`, xác định phần bị ảnh hưởng (`web-app`, `mobile-app`, hay cả hai).
2. **Khởi tạo nhật ký truy vết**: Bắt buộc khởi tạo tệp log tại `docs/logs/YYYY-MM-DD_<task_slug>.md` trước khi sửa mã nguồn:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .agents/skills/swarm-dispatch/scripts/init_log.ps1 -TaskSlug "<slug>" -TaskTitle "<Tên task>" -AgentName "<agent>"
   ```
3. **Thử nghiệm trên Web Lab trước (nếu là tính năng router mới)**: `router-api-specialist` + `web-lab-specialist` xác minh payload thực tế qua `web-app/`.
4. **Triển khai lên Mobile App (Flutter)**: `flutter-ui-specialist` đưa tính năng lên `mobile-app/` với chuẩn Liquid Glass, hỗ trợ đồng thời Android & iOS.
5. **Kiểm tra chất lượng (QA)**: `qa-release-specialist` chạy `py_compile`, `flutter analyze`, `flutter test`, kiểm tra rò rỉ tài nguyên và build.
6. **Báo cáo & Đóng log**: Cập nhật trạng thái `✅ Hoàn thành` trong file log và `docs/logs/README.md`, báo cáo kết quả cho người dùng.

---

## 📐 3. Quy Chuẩn Kỹ Thuật Dự Án (Engineering Standards)

1. **Web App (`web-app/`)**:
   - Python 3.10+ chỉ dùng Standard Library (không cần `pip install`).
   - Cấu hình kết nối qua `web-app/.env` (không commit `.env`, chỉ commit `.env.example`).
2. **Mobile App (`mobile-app/`)**:
   - Flutter stable (Dart SDK `>=3.5.0 <4.0.0`), hỗ trợ Android & iOS.
   - Mật khẩu quản trị lưu an toàn bằng `flutter_secure_storage` (Keystore/Keychain), không lưu plain text.
   - iOS bật `NSAllowsLocalNetworking` và `NSLocalNetworkUsageDescription` để kết nối HTTP nội bộ tới router.
3. **Triết lý sản phẩm Zero Ads**:
   - **Tuyệt đối 100% không tích hợp bất kỳ SDK quảng cáo nào**.
4. **Quản lý phát hành (Semantic Versioning)**:
   - Định dạng phiên bản trong `mobile-app/pubspec.yaml`: `MAJOR.MINOR.PATCH+BUILD` (VD: `1.0.0+1` -> `1.0.1+2`).
   - Mọi bản release đẩy Git Tag `vX.Y.Z` để kích hoạt `.github/workflows/release.yml` tự động build Android APK + iOS artifact và xuất bản trên GitHub Releases.
