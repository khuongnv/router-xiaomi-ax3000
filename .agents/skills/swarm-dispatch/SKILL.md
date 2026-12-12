---
name: swarm-dispatch
description: >-
  Dispatches and coordinates tasks across the Mi Router AX3000 swarm agents
  (lead-architect, router-api-specialist, web-lab-specialist, flutter-ui-specialist, qa-release-specialist).
  Use this skill whenever a user requests to assign, plan, delegate, or execute a new feature, bug fix,
  Web Lab prototype, Flutter UI change, or release deployment in this project.
---

# 🐝 Swarm Dispatch Skill - Quy Trình Giao Việc & Điều Phối Swarm

Skill này hướng dẫn quy trình tiêu chuẩn để tiếp nhận yêu cầu, phân rã nhiệm vụ cho Web App & Flutter Mobile App, giám sát chất lượng và tự động duy trì nhật ký truy vết (`docs/logs/*.md`).

---

## ⚡ Quy Trình 6 Bước Giao Việc & Thực Thi

```mermaid
flowchart LR
    S1[1. Phân Tích & Chọn Agent] --> S2[2. Khởi Tạo Log docs/logs/]
    S2 --> S3[3. Web Lab Test]
    S3 --> S4[4. Flutter Mobile App]
    S4 --> S5[5. QA & Build Check]
    S5 --> S6[6. Đóng Log & Báo Cáo]
```

### Bước 1: Tiếp Nhận & Phân Luồng Yêu Cầu
Tra cứu [Ma Trận Điều Phối](./references/dispatch_matrix.md) để chọn Agent chủ trì:
- **`router-api-specialist`**: LuCI API, đăng nhập SHA1/SHA256, `router_client.py`, `router_api.dart`, `credentials_store.dart`.
- **`web-lab-specialist`**: `web-app/server.py`, `web-app/static/index.html`, công cụ test local.
- **`flutter-ui-specialist`**: `mobile-app/lib/ui/*`, `mobile-app/lib/core/theme/*`, hỗ trợ Android & iOS.
- **`qa-release-specialist`**: `py_compile`, `flutter analyze`, `flutter test`, `deploy-app`, GitHub Actions.
- **`lead-architect`**: Kiến trúc chung, đồng bộ Web-Mobile, quản lý `docs/logs/`.

### Bước 2: BẮT BUỘC - Khởi Tạo Nhật Ký Truy Vết (`docs/logs/`)
```powershell
powershell -ExecutionPolicy Bypass -File .agents/skills/swarm-dispatch/scripts/init_log.ps1 -TaskSlug "<slug_ngan_gon>" -TaskTitle "<Tên_nhiệm_vụ>" -AgentName "<ten_agent>"
```

### Bước 3–5: Triển Khai & Kiểm Thử
- Thử nghiệm endpoint mới trên `web-app/` trước khi đưa vào `mobile-app/`.
- Tuân thủ `docs/rules/rule_router_api.md`, `docs/rules/rule_flutter_architecture.md`, `docs/rules/rule_ui_ux_liquid_glass.md`.
- Xác minh bằng `python -m py_compile`, `flutter analyze` và `flutter test`.

### Bước 6: Hoàn Thiện Log & Báo Cáo
- Cập nhật trạng thái `✅ Hoàn thành` trong `docs/logs/YYYY-MM-DD_<slug>.md` và `docs/logs/README.md`.
- Báo cáo kết quả kèm danh sách file thay đổi.
