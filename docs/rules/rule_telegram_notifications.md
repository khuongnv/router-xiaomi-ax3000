# 📢 QUY TẮC THÔNG BÁO TELEGRAM CHO HOẠT ĐỘNG AGENT
## Dự án: Mi Router AX3000

- Cấu hình token và channel ID trong `.inv` ở thư mục gốc (sao chép từ `.inv_simple`, đã nằm trong `.gitignore`, chỉ lưu local không đẩy lên Git).
- Nếu chưa tạo `.inv`, script tự bỏ qua nhẹ nhàng không làm lỗi tiến trình.
- Công cụ gửi thông báo:
  - Windows PowerShell: `.agents/scripts/send_telegram.ps1`
  - Cross-platform Python: `.agents/scripts/send_telegram.py`
- Các mã Action hỗ trợ: `TASK_START`, `TASK_FINISH`, `PLAN_START`, `PLAN_FINISH`, `PROCESS_START`, `PROCESS_FINISH`, `FIX_START`, `FIX_FINISH`, `GIT_SYNC`, `BUILD_START`, `BUILD_FINISH`, `CUSTOM`.
