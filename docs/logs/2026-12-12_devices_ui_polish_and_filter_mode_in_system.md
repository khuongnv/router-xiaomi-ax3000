# 📋 Nhật Ký Thực Thi: Chuyển Blacklist/Whitelist sang Hệ thống & Tối ưu UI Thiết bị Mobile

- **Ngày thực thi**: 2026-12-12
- **Agent chủ trì**: `flutter-ui-specialist` (phối hợp `web-lab-specialist`, `qa-release-specialist`)
- **Kế hoạch liên quan**:
  - `docs/plans/PLAN_20261212_06_FLUTTER_UI.md`
  - `docs/plans/PLAN_20261212_06_ROUTER_WEB.md`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Tóm Tắt Thay Đổi

1. **Chuyển `Blacklist ↔ Whitelist` sang tab Hệ thống** (cả Mobile Flutter & Web Lab):
   - `mobile-app/lib/ui/screens/system_screen.dart`: Thêm mục **Kiểm soát truy cập Wi-Fi (Chế độ lọc MAC)** với segmented pill `Blacklist` / `Whitelist` dùng icon vector, giữ nguyên quy trình an toàn 3 bước tự thêm toàn bộ máy online khi bật Whitelist.
   - `mobile-app/lib/ui/screens/home_shell.dart`: Truyền `onOpenSystem` vào `DevicesScreen`.
   - `web-app/static/index.html`: Di chuyển segmented control `Blacklist`/`Whitelist` sang `#sys`, giữ badge chỉ đọc + nút nhảy nhanh sang Hệ thống ở `#dev`.
2. **Tái thiết kế màn hình `Thiết bị` chuẩn Liquid Glass Mobile (`mobile-app/lib/ui/screens/devices_screen.dart` & `glass_stat_filter_bar.dart`)**:
   - Thay thế hoàn toàn `ChoiceChip` Material 3 và emoji màu bằng `GlassStatFilterBar` (1 dải kính liền mạch chia đều vừa khít màn hình 360dp+, hiển thị con số thống kê `tabularFigures` ở trên + nhãn gọn ở dưới).
   - Thu gọn phần đỉnh thành Header Strip 1 dòng (mode pill chỉ đọc + micro-pill `Dọn (N)` + menu kính mờ `⋯`) và Search Capsule cao 40dp có nút xoá nhanh `×`.
   - Thu gọn cảnh báo thành 1 dòng chạm để xem chi tiết; tinh gọn `_DeviceRowCard` (avatar `36dp` + chấm xanh online, tên + badge băng tần, 1 dòng `IP · MAC`, thời gian dùng gần nhất, `CupertinoSwitch` tỷ lệ `0.84`, chạm để mở Bottom Sheet chi tiết & Đổi tên).
3. **Kiểm thử (`mobile-app/test/widget_test.dart`)**:
   - Thêm widget test xác minh `GlassStatFilterBar` trên màn hình hẹp 360dp không dùng `ChoiceChip` và không tràn layout.

---

## 2. Kết Quả Kiểm Chứng

- `python -m py_compile web-app/server.py web-app/router_client.py`: **PASS**
- `flutter analyze --no-fatal-infos`: **PASS** (0 lỗi, 0 cảnh báo)
- `flutter test`: **PASS** (`12/12` test thành công)
- Nhật ký thực thi:
  - `docs/processes/PROCESS_20261212_06_FLUTTER_UI.md`
  - `docs/processes/PROCESS_20261212_06_ROUTER_WEB.md`
