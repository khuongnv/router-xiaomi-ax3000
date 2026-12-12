# 💎 Quy Tắc Thiết Kế UI/UX Liquid Glass x Apple Music HIG

Tài liệu này là quy chuẩn bắt buộc dành cho **`flutter-ui-specialist`**, **`web-lab-specialist`** và toàn bộ Swarm Agent khi xây dựng hoặc tinh chỉnh giao diện cho dự án **Mi Router AX3000** (kế thừa từ hệ thống thiết kế dự án `Ping`).

---

## 🎨 1. Hệ Thống Màu Sắc & Bảng Token (Design Tokens)

Token trong `mobile-app/lib/core/theme/app_colors.dart` và `web-app/static/index.html` phải giữ đồng bộ:

- **Chủ đề chủ đạo**: Dark Mode AMOLED chuyên nghiệp.
- **Nền gốc (Background)**: `#000000` (Đen tuyền 100%, không dùng màu xám nhờ nhờ).
- **Màu nhấn thương hiệu (Primary Accent)**:
  - `#FF6900` (Mi Orange) cho các hành động chính và thương hiệu Xiaomi Router.
  - `#0A84FF` (Apple System Blue) cho chỉ số Upload / chi tiết kỹ thuật.
- **Màu trạng thái mạng & thiết bị**:
  - 🟢 `#34C759` (Apple Neon Green): Online, Download, trạng thái bình thường.
  - 🟡 `#FF9F0A` (Apple Amber Yellow): Cảnh báo mạng, đang cập nhật.
  - 🔴 `#FF453A` (Apple Vivid Red): Bị chặn, lỗi, nút hành động nguy hiểm (Chặn / Khởi động lại).
- **Màu bề mặt kính (Surface Glass)**:
  - Thẻ kính (`GlassCard`): `#1C1C1E` với độ trong suốt `alpha ~ 0.78`.
  - Thanh điều hướng đáy nổi (`FloatingGlassNavBar`): `#161618` với `alpha ~ 0.88` + `BackdropFilter(sigma: 24)`.
- **Viền phản quang (Luminous Rim)**:
  - Đường viền `0.75dp` với sắc trắng bán trong suốt (`rgba(255,255,255,0.14)`).

---

## 🫧 2. Cấu Trúc Thành Phần Kính Lỏng (Liquid Glass Components)

### 2.1. Thẻ Kính Lỏng (`GlassCard` / `.card`)
- Bo góc lớn: `20px` – `22dp` (Apple Continuous Squircle).
- Viền nổi phản quang `0.75dp`, gradient ánh sáng nhẹ góc trên trái.
- Padding thông thoáng: `16dp` – `18dp`.
- **Hiệu năng 60/120 FPS**: Trên Flutter, không lồng `BackdropFilter` vào từng item của `ListView` / `GridView` để tránh sụt khung hình.

### 2.2. Thanh Điều Hướng Đáy Nổi (`FloatingGlassNavBar`)
- Treo nổi cách đáy màn hình `16dp`, bo tròn dạng viên thuốc (`radius = 32dp`), dùng `BackdropFilter` kính mờ.
- Con trượt chọn tab dạng **Capsule Pill** chuyển động đàn hồi (`Curves.easeOutBack` trên Flutter, `cubic-bezier(.34,1.56,.64,1)` trên Web).
- Các màn hình cuộn phải thêm `kDockSpacer` ở cuối để nội dung không bị dock nổi che mất.

### 2.3. Phản Hồi & Xác Nhận An Toàn
- Thông báo trạng thái dùng `SnackBar` nổi bo tròn kính lỏng / toast trượt đàn hồi.
- Mọi hành động ảnh hưởng kết nối (Chặn/Bỏ chặn, Lưu cấu hình WiFi, Bật/Tắt WiFi, Khởi động lại Router) đều yêu cầu xác nhận rõ ràng trước khi thực thi.

---

## 🚫 3. Các Điều Cấm Kỵ (Prohibitions)

1. ❌ **CẤM tích hợp banner hoặc popup quảng cáo**: Cam kết Zero Ads 100%.
2. ❌ **CẤM dùng nền xám nhạt cho Dark Mode**: Bắt buộc nền AMOLED `#000000`.
3. ❌ **CẤM để Timer polling chạy ngầm khi chuyển tab hoặc đóng màn hình**: Luôn `cancel()` `Timer` và `dispose()` `TextEditingController`.
4. ❌ **CẤM chuyển động cứng đơ**: Ưu tiên curve đàn hồi tự nhiên (spring-like) cho điều hướng và nút bấm.
