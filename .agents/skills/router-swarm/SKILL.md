---
name: router-swarm
description: Operational runbook and multi-agent coordination protocol for the Mi Router AX3000 (Web Lab + Flutter Mobile App) project.
---

# Mi Router AX3000 - Swarm Coordination Skill

Skill này cung cấp cẩm nang vận hành, phân chia vai trò và kịch bản phối hợp chuẩn giữa các agent trong Swarm Agent dành cho dự án **Mi Router AX3000 (Zero Ads - Liquid Glass Edition)**.

---

## 👥 Danh Sách Swarm Subagents & Vai Trò

| Subagent Name | Lĩnh vực chuyên môn | Khi nào triệu hồi? |
| :--- | :--- | :--- |
| `router-api-specialist` | Xiaomi LuCI API, SHA1/SHA256 login, `stok`, `probe.py`, `scan.py`, `router_api.dart`, `credentials_store.dart` | Khi thêm endpoint mới, xử lý xác thực, sửa lỗi parse JSON hoặc bảo mật lưu trữ |
| `web-lab-specialist` | Local Python HTTP proxy (`web-app/server.py`) và Web UI (`web-app/static/index.html`) | Khi dựng bản thử nghiệm tính năng router trên web local trước khi làm mobile |
| `flutter-ui-specialist` | Flutter (Android & iOS), Liquid Glass, `GlassCard`, `FloatingGlassNavBar`, màn hình chức năng | Khi thiết kế/nâng cấp màn hình mobile app, đồng bộ token màu sắc và trải nghiệm |
| `qa-release-specialist` | `py_compile`, `flutter analyze`, `flutter test`, build Android APK / iOS, GitHub Releases | Khi kiểm tra chất lượng, tối ưu lifecycle và phát hành bản cập nhật mới |
| `lead-architect` | Điều phối tổng thể, kiến trúc 2 phần (`web-app` + `mobile-app`), nhật ký `docs/logs/` | Khi phân rã yêu cầu lớn, đồng bộ hợp đồng API Web-Mobile, khởi tạo log |

---

## 🛠 Kịch Bản Phối Hợp Mẫu (Standard Workflows)

### Kịch bản 1: Thêm Tính Năng Router Mới (Web Lab Trước -> Mobile App Sau)
1. **`lead-architect`**: Khởi tạo log tại `docs/logs/` và xác định endpoint LuCI cần dùng.
2. **`router-api-specialist`**: Dùng `web-app/tools/scan.py` (chỉ đọc) hoặc API Console để xác nhận cấu trúc JSON trả về từ AX3000 thật.
3. **`web-lab-specialist`**: Bổ sung tính năng lên `web-app/static/index.html` để kiểm thử nhanh trên trình duyệt local (`http://127.0.0.1:8088`).
4. **`flutter-ui-specialist`**: Triển khai tính năng tương ứng lên `mobile-app/lib/ui/screens/` theo chuẩn Liquid Glass.
5. **`qa-release-specialist`**: Chạy `python -m py_compile`, `flutter analyze`, `flutter test` và kiểm tra build.

### Kịch bản 2: Phát Hành Phiên Bản Mới (Release Pipeline)
1. **`lead-architect`**: Khởi tạo log phát hành tại `docs/logs/`.
2. **`qa-release-specialist`**:
   - Kiểm tra chất lượng: `flutter analyze` & `flutter test` trong `mobile-app/`.
   - Kích hoạt skill [deploy-app](../deploy-app/SKILL.md):
     ```powershell
     powershell -ExecutionPolicy Bypass -File .agents/skills/deploy-app/scripts/deploy.ps1 -BumpType patch -ReleaseTitle "Cải thiện độ ổn định"
     ```
3. Xác nhận GitHub Actions (`.github/workflows/release.yml`) xuất bản APK Android & artifact iOS lên GitHub Releases.

---

## 📋 Bảng Kiểm Tra Trước Khi Hoàn Thành Task (Definition of Done)

- [ ] **BẮT BUỘC**: Đã khởi tạo và cập nhật đầy đủ nhật ký trong `docs/logs/YYYY-MM-DD_<task_slug>.md` và `docs/logs/README.md`.
- [ ] Không hardcode mật khẩu router thật; tuân thủ `web-app/.env` và `FlutterSecureStorage`.
- [ ] Tuân thủ triết lý **Zero Ads 100%** và chuẩn **Liquid Glass** (nền `#000000`, viền `0.75dp`).
- [ ] Đồng bộ logic xác thực giữa `web-app/router_client.py` và `mobile-app/lib/data/router/router_api.dart`.
- [ ] Đã pass kiểm tra cú pháp Python (`py_compile`), `flutter analyze` và `flutter test`.
