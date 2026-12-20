# PROCESS 20261220-01 — FLUTTER MOBILE (`mobile/`): Giảm tải bão gọi `/sync` & tách biệt trạng thái kết nối Router

- **Ngày thực thi**: 2026-12-20
- **Kế hoạch tham chiếu**: `docs/plans/PLAN_20261220_01_FLUTTER_UI.md`
- **Phụ trách**: `flutter-ui-specialist`, `qa-release-specialist`
- **Trạng thái**: ✅ Hoàn thành

---

## 1. Các thay đổi đã thực hiện

1. **`mobile/lib/data/models/device_models.dart`**:
   - Bổ sung trường tương thích ngược trên `RouterDiagnostics`: `routerReachable`, `consecutiveSyncErrors`, `lastSyncError`, `autoReconcileEnabled`.
   - Bổ sung trường trên `DeviceItem`: `syncStatus`, `syncError`.
2. **`mobile/lib/core/utils/formatters.dart`**:
   - Bổ sung nhãn tiếng Việt trong `operationActionLabel` cho `auto_reconcile` (*Tự động đồng bộ DB → Router*) và `startup_recovery` (*Tự khóa Whitelist sau khởi động lại*).
3. **`mobile/lib/ui/screens/devices_screen.dart`**:
   - Đổi `_autoSyncTimer` định kỳ (25 giây) từ `_syncSilent()` (`POST /api/v1/devices/sync`) sang `_reloadDbOnly()` (`GET /api/v1/devices?source=db`), loại bỏ hoàn toàn các lệnh `/sync` dư thừa bắn lên Router Xiaomi AX3000 khi Backend Poller 24/7 đã tự đồng bộ mỗi 15 giây.
   - Khi đồng hồ đếm ngược hẹn giờ chạm `0`, chờ nhẹ `2 giây` rồi gọi `_reloadDbOnly()` thay vì bắn đồng loạt `/sync`.
   - Nâng cấp `_buildSyncPill()` phân biệt rõ trạng thái **`Router tạm bận`** (`routerReachable == false`, màu hổ phách) với **`X lệch Router`** (`driftCount > 0`, màu đỏ).
4. **`mobile/test/widget_test.dart`**:
   - Bổ sung kiểm chứng parse `router_reachable`, `consecutive_sync_errors`, `last_sync_error`, `sync_status`, `sync_error` và nhãn `operationActionLabel`.

---

## 2. Kết quả kiểm chứng

- `flutter test --no-pub`: **PASS** (`6/6` tests passed).
- `dart analyze`: **PASS** (0 errors, 0 warnings).
