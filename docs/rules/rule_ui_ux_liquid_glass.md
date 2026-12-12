# 💎 QUY TẮC THIẾT KẾ UI/UX LIQUID GLASS x APPLE MUSIC HIG
## Dự án: Mi Router AX3000 (`com.khuongnv.mirouter`)

> Đồng bộ với `.agents/rules/ui-ux-liquid-glass.md` và kế thừa phong cách dự án `Ping`.

- **Nền AMOLED**: `#000000` đen tuyền.
- **Thẻ kính lỏng (`GlassCard`)**: `#1C1C1E` (~78% alpha), bo góc `22dp`, viền phản quang `0.75dp` (`rgba(255,255,255,0.14)`). Không dùng `BackdropFilter` trong item của list cuộn.
- **Dock nổi (`FloatingGlassNavBar`)**: `#161618` (~88% alpha) + `BackdropFilter(sigma: 24)`, dạng viên thuốc (`radius = 32dp`), con trượt Capsule Pill chuyển động đàn hồi (`Curves.easeOutBack`).
- **Màu nhấn & trạng thái**: Mi Orange `#FF6900`, Blue `#0A84FF`, Green `#34C759`, Amber `#FF9F0A`, Red `#FF453A`.
- **Zero Ads 100%**.
