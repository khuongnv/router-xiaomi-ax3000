# PLAN 20261212-06 — FLUTTER UI: Chuyển Blacklist ↔ Whitelist sang Hệ thống & Tối ưu giao diện Thiết bị trên Mobile

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `mobile-app/` (Flutter Android & iOS)
- **Phụ trách**: `flutter-ui-specialist`, `lead-architect`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Bối cảnh & Vấn đề cần giải quyết

Qua quá trình sử dụng thực tế trên điện thoại, màn hình **Thiết bị (`DevicesScreen`)** hiện bộc lộ 2 nhóm vấn đề rõ rệt:

1. **Nguy cơ bấm nhầm chế độ lọc `Blacklist ↔ Whitelist`**:
   - Khối chuyển đổi `Blacklist ↔ Whitelist` đang đặt ngay trên cùng màn hình Thiết bị. Đây là thiết lập bảo mật cấp hệ thống (rất ít khi thay đổi), đặt chung chỗ với thao tác hằng ngày dễ gây nhầm lẫn hoặc thao tác ngoài ý muốn.
2. **Bố cục màn hình Thiết bị chưa tinh tế & quá chật trên Mobile**:
   - Phía trên danh sách đang có tới **5–6 tầng cố định** (Card chuyển chế độ, ô Search full-height, hàng `ChoiceChip`, hộp cảnh báo vàng, hàng nút `Dọn offline`/`Hiện lại`, nút hành động hàng loạt), chiếm gần **50–60% chiều cao màn hình** trước khi hiển thị thiết bị đầu tiên.
   - Các tab thống kê / bộ lọc hiện dùng `ChoiceChip` mặc định của Material 3: chiều cao lớn (~48dp), khoảng đệm thô, gắn emoji màu (`✅`, `🚫`) nên lạc tông so với ngôn ngữ **Liquid Glass x Apple Music HIG** của phần còn lại trong app (nền AMOLED `#000000`, viền `0.75dp` phản quang, viên thuốc chuyển động đàn hồi).
   - Các nút phụ như `Dọn offline` / `Hiện lại` dùng `FilledButton.tonalIcon` cỡ lớn như nút CTA chính.
   - Thẻ thiết bị gộp `IP · MAC · 5G · 94%` vào một chuỗi dài dễ bị xuống dòng lộn xộn; công tắc `CupertinoSwitch` ở kích thước gốc hơi thô so với mật độ chữ mobile.

---

## 2. Mục tiêu thiết kế

1. **Tách rõ cấu hình hệ thống khỏi thao tác hằng ngày**:
   - Di chuyển toàn bộ cụm điều khiển **Chế độ lọc Wi-Fi (`Blacklist ↔ Whitelist`)** (kèm luồng chuyển Whitelist an toàn 3 bước & nút đồng bộ máy online) sang tab **Hệ thống (`SystemScreen`)**.
   - Trên màn hình **Thiết bị (`DevicesScreen`)**, chỉ giữ một **nhãn trạng thái chỉ đọc siêu gọn** (VD: `● Whitelist · 7 cho phép` hoặc `● Blacklist · 1 chặn`). Bấm vào nhãn này sẽ điều hướng sang tab **Hệ thống** nếu người dùng muốn đổi chế độ.
2. **Nâng cấp bộ lọc & thống kê sang chuẩn Liquid Glass Segmented Stat Bar**:
   - Loại bỏ hoàn toàn `ChoiceChip` Material 3 và các emoji lòe loẹt (`✅`, `🚫`).
   - Thiết kế thanh **Segmented Stat Filter** hợp nhất thống kê + bộ lọc trong một dải kính duy nhất vừa khít chiều ngang màn hình điện thoại (không cần cuộn ngang bị cắt chữ).
3. **Thu gọn vùng đỉnh & nâng tầm thẻ thiết bị**:
   - Giảm chiều cao vùng cố định phía trên từ ~310dp xuống còn ~125dp để thấy ngay **5–6 thiết bị** khi mở tab.
   - Gom các nút thao tác phụ (`Dọn offline`, `Hiện lại`, `Bỏ chặn tất cả`, `Đồng bộ online`) vào thanh công cụ siêu mảnh + menu `⋯` dạng kính mờ.
   - Tinh gọn bố cục mỗi **Device Card** theo 3 tầng thông tin sắc nét, dễ quét bằng mắt trên màn hình nhỏ.

---

## 3. Chi tiết thay đổi theo từng tệp

### 3.1. `mobile-app/lib/ui/screens/home_shell.dart`
- Truyền thêm callback `onOpenSystem: () => setState(() => _idx = 3)` vào `DevicesScreen` để người dùng có thể nhấn vào chip trạng thái chế độ lọc trên màn hình Thiết bị và nhảy nhanh sang tab **Hệ thống**.
- Giữ nguyên cơ chế chỉ dựng tab đang mở (`switch (_idx)`), đảm bảo khi đổi chế độ ở **Hệ thống** rồi quay lại **Thiết bị**, dữ liệu tự động làm mới ngay lập tức và không chạy timer nền.

### 3.2. `mobile-app/lib/ui/screens/system_screen.dart`
- Tích hợp `DeviceBlockService(widget.api)` trong `_SystemScreenState` để nạp snapshot chẩn đoán lọc MAC (`RouterBlockDiagnostics`) + danh sách thiết bị đang online khi cần chuyển sang Whitelist.
- Thêm mục **`SectionTitle('Kiểm soát truy cập Wi-Fi')`** và một **`GlassCard`** chuyên biệt đặt ngay trên phần `Tên router`:
  - **Tiêu đề + mô tả trạng thái**: Hiển thị rõ chế độ đang chạy (`Blacklist` hoặc `Whitelist`) cùng số lượng rule hiện hành.
  - **Segmented Switcher `Blacklist` / `Whitelist`**:
    - Dùng icon vector chuẩn Material/Apple (`Icons.block_rounded` và `Icons.verified_user_rounded`) thay cho emoji.
    - Nằm trong khay kính tối (`#0E0E10`, viền `0.75dp` `AppColors.rim`, bo tròn viên thuốc `999dp`), tab đang chọn có nền tint nhẹ (`AppColors.bad` / `AppColors.good`) + chuyển động đàn hồi `Curves.easeOutBack`.
  - **Giữ nguyên toàn bộ luồng an toàn**:
    - Chuyển `Blacklist → Whitelist`: hiển thị hộp thoại xác nhận liệt kê các máy đang online sẽ được tự động nạp vào Whitelist trước khi bật, tránh mất kết nối.
    - Chuyển `Whitelist → Blacklist`: yêu cầu xác nhận trước khi thực thi.
    - Nếu đang ở Whitelist và phát hiện thiết bị đang online chưa có trong Whitelist: hiển thị nút gọn `+ Thêm N máy đang online vào Whitelist`.
    - Hiển thị cảnh báo liên quan (Wi-Fi MAC Filter đang tắt hoặc thiết bị trong Whitelist bật MAC ngẫu nhiên) ngay trong thẻ này.

### 3.3. `mobile-app/lib/ui/screens/devices_screen.dart`
Loại bỏ toàn bộ hàm & widget chuyển đổi `Blacklist ↔ Whitelist` (`_switchMode`, `_ModeSegment`) ra khỏi `DevicesScreen`, đồng thời tái thiết kế UI theo 4 khu vực tinh tế:

#### A. Header Strip siêu gọn (1 dòng ~32dp)
- **Trái**: **Mode Indicator Pill** (chỉ đọc):
  - Chấm màu `6dp` (`AppColors.good` khi Whitelist, `AppColors.bad`/`AppColors.textSecondary` khi Blacklist) + chữ `12sp` (`Whitelist · 7` hoặc `Blacklist · 1 chặn`) + mũi tên nhỏ `Icons.chevron_right_rounded`.
  - Bấm vào gọi `widget.onOpenSystem?.call()` để chuyển sang tab Hệ thống (tránh bấm nhầm đổi chế độ ngay trên màn Thiết bị).
- **Phải**:
  - Micro-pill **`Dọn (N)`** (`height: 28dp`, icon `Icons.cleaning_services_rounded` `13dp`, `11.5sp`) chỉ hiện khi `cleanableCount > 0`.
  - Nút **`⋯`** (`PopupMenuButton`, nền kính `#1C1C1E`, bo góc `16dp`, viền `0.75dp`) chứa các hành động ít dùng:
    - *Hiện lại thiết bị đã ẩn (N)* (khi `_hiddenCount > 0`)
    - *Thêm N máy online vào Whitelist* (khi ở Whitelist & có máy online chưa có trong Whitelist)
    - *Bỏ chặn tất cả (N)* (khi ở Blacklist & có máy bị chặn)
    - *Đổi chế độ lọc (Hệ thống)*
    - *Làm mới danh sách*

#### B. Thanh tìm kiếm Liquid Glass mảnh (~40dp)
- Dùng `TextEditingController` (nhớ `dispose()` trong `State.dispose`) kết hợp nút xoá nhanh `×` khi `_query.isNotEmpty`.
- Kiểu dáng **iOS Search Capsule**: chiều cao cố định gọn gàng (`contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 9)`), bo góc `14dp`, nền `AppColors.glass`, viền `0.75dp` `AppColors.rim`, chữ gợi ý `13.5sp`, icon tìm kiếm `18dp`.

#### C. Thanh Thống kê kiêm Bộ lọc (`_GlassStatFilterBar`) — Thay thế hoàn toàn `ChoiceChip`
- Một thanh kính liền mạch duy nhất (`Container` bo góc `16dp`, nền `#121214`, viền `0.75dp` `AppColors.rim`, padding `3dp`), chia đều bằng `Row` + `Expanded` cho từng mục:
  - Ở **Blacklist** (3 mục): `Tất cả`, `Online`, `Đang chặn`
  - Ở **Whitelist** (4 mục): `Tất cả`, `Online`, `Cho phép`, `Chưa phép`
- Mỗi ô (`_StatFilterSegment`) hiển thị gọn 2 dòng căn giữa, **không dùng emoji**:
  - Dòng trên: **Con số thống kê** (`15sp`, `FontWeight.w700`, `FontFeature.tabularFigures()`) có màu nhấn nhẹ theo trạng thái khi chọn (`AppColors.textPrimary` / `AppColors.good` / `AppColors.bad`).
  - Dòng dưới: **Nhãn ngắn gọn** (`10.5sp`, `FontWeight.w600`, `maxLines: 1`, `overflow: TextOverflow.ellipsis`).
- Trạng thái được chọn dùng `AnimatedContainer` (`220ms`, `Curves.easeOutBack`) với nền kính nổi (`activeColor.withValues(alpha: 0.16)`) và viền phản quang mảnh `0.75dp` (`activeColor.withValues(alpha: 0.45)`).
- Tổng chiều cao chỉ ~48dp nhưng kiêm luôn **thẻ thống kê số lượng + bộ lọc chuyển tab**, vừa khít mọi màn hình điện thoại từ 360dp trở lên.

#### D. Cảnh báo gọn & Thẻ thiết bị (`_DeviceRowCard`)
- **Cảnh báo (nếu có)**: Thu gọn thành 1 dòng chip nhỏ có thể chạm để xem chi tiết trong `AlertDialog` (không còn khối vàng lớn cố định).
- **Thẻ thiết bị**:
  - Margin dọc gọn hơn (`EdgeInsets.symmetric(vertical: 4.5)`), padding `EdgeInsets.symmetric(horizontal: 13, vertical: 11)`, bo góc `18dp` (vẫn là Liquid Glass `0.75dp` rim, không dùng `BackdropFilter` trong `ListView.builder` để giữ 60/120 FPS).
  - **Avatar `36dp`** hình tròn + **Online dot `8dp`** màu `#34C759` viền đen `#1C1C1E` gắn ở góc dưới phải khi thiết bị đang online (nhìn phát biết ngay trạng thái kết nối).
  - **Thông tin 3 tầng rõ ràng**:
    1. Tên thiết bị (`14sp`, `w600`) + nhãn băng tần mảnh sát bên (`5G · 94%` / `2.4G` / `LAN`, `10.5sp`, nền trắng mờ `8%`).
    2. Địa chỉ kỹ thuật 1 dòng gọn: `IP` (nếu có) + `MAC` chữ nhỏ `11.5sp`, màu `AppColors.textSecondary`, font `tabularFigures`.
    3. Thời gian dùng gần nhất (`11sp`, icon `schedule_rounded` `12dp`) + micro-pill cảnh báo nếu cần (`Vẫn online`, `MAC ngẫu nhiên ⓘ`, `Chặn WAN cũ`). Không lặp lại tag dư thừa kiểu "Trong Whitelist" / "Cho phép" khi trạng thái của nút Toggle đã thể hiện rõ ràng.
  - **Công tắc Toggle bên phải**: `Transform.scale(scale: 0.84, child: CupertinoSwitch(...))` gọn gàng chuẩn iOS list row, kèm `CircularProgressIndicator` `16dp` khi đang gọi API.
  - Hỗ trợ nhấn vào thẻ để xem tuỳ chọn nhanh / **Đổi tên thiết bị** (ngoài `onLongPress` cũ, giúp người dùng mobile dễ khám phá hơn).

### 3.4. Kiểm thử (`mobile-app/test/widget_test.dart`)
- Giữ nguyên toàn bộ 11 unit test hiện có.
- Bổ sung widget test cho `_GlassStatFilterBar` / `DevicesScreen` (hoặc tách widget `GlassStatFilterBar` tái sử dụng trong `mobile-app/lib/ui/widgets/glass_stat_filter_bar.dart`) để kiểm chứng:
  - Không còn render `ChoiceChip` hay nút chuyển `Blacklist`/`Whitelist` trực tiếp trên `DevicesScreen`.
  - Hiển thị đầy đủ các phân đoạn thống kê & chọn lọc chính xác.

---

## 4. Ràng buộc & Rủi ro

- **Hiệu năng 60/120 FPS**: Tuyệt đối không dùng `BackdropFilter` bên trong `ListView.builder` của `DevicesScreen`.
- **Quản lý tài nguyên**: `TextEditingController` cho ô tìm kiếm trong `DevicesScreen` phải được `dispose()` đúng cách.
- **Không phá vỡ logic router**: Toàn bộ logic gọi LuCI API vẫn đi qua `DeviceBlockService` đã kiểm chứng thực tế trên AX3000 (`RA80 / 1.0.46`).

---

## 5. Kế hoạch kiểm chứng sau khi thực thi

1. `flutter analyze --no-fatal-infos` → 0 lỗi, 0 cảnh báo.
2. `flutter test` → toàn bộ unit & widget test PASS.
3. Kiểm tra thực tế bố cục trên màn hình hẹp (width ~360dp) bằng widget test để đảm bảo 0 lỗi `RenderFlex overflowed`.
