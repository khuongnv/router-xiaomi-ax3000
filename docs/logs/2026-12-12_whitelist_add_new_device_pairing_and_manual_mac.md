# 📋 Nhật Ký Thực Thi: Thêm thiết bị mới ở chế độ Whitelist (Ghép nối nhanh 3 phút & Nhập MAC thủ công)

- **Ngày thực thi**: 2026-12-12
- **Agent chủ trì**: `router-api-specialist` (phối hợp `web-lab-specialist`, `flutter-ui-specialist`, `qa-release-specialist`)
- **Kế hoạch liên quan**:
  - `docs/plans/PLAN_20261212_09_ROUTER_WEB.md`
  - `docs/plans/PLAN_20261212_09_FLUTTER_UI.md`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Tóm Tắt Thay Đổi

1. **Kiểm chứng thực tế trên Xiaomi AX3000 (`RA80 / 1.0.46`)**: Xác nhận `edit_device?mac=<NEW_MAC>&model=1&option=0` thêm thẳng MAC mới chưa từng kết nối vào Whitelist (`code: 0`, `wl_count: 6 → 7 → 6`).
2. **Web Lab (`web-app/static/index.html`)**: Bổ sung nút `+ Thêm máy mới` và panel 2 chế độ (*Ghép nối nhanh 3 phút* & *Nhập MAC thủ công*).
3. **Mobile App (`mobile-app/`)**:
   - `device_block_service.dart` & `device_activity_store.dart`: chuẩn hoá MAC, mở/khoá cửa sổ ghép nối, quét máy mới và lưu mốc hết hạn chống quên khoá.
   - `add_whitelist_device_sheet.dart` & `devices_screen.dart`: nút `+ Thêm` trên Header Strip, Liquid Glass Bottom Sheet 2 tab, tự khoá sau 3 phút, banner cảnh báo quên khoá kèm nút `Khoá lại` 1 chạm.
   - `widget_test.dart`: bổ sung test `parseAndFormatMac` và `pairingExpiresAt`.

---

## 2. Kết Quả Kiểm Chứng

- Router thật AX3000 (`192.168.31.1`): **PASS**
- `python -m py_compile ...`: **PASS**
- `flutter analyze --no-fatal-infos`: **PASS** (0 lỗi, 0 cảnh báo)
- `flutter test`: **PASS** (`15/15` test thành công)
- Nhật ký thực thi:
  - `docs/processes/PROCESS_20261212_09_ROUTER_WEB.md`
  - `docs/processes/PROCESS_20261212_09_FLUTTER_UI.md`
