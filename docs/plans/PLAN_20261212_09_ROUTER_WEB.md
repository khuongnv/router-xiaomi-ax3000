# PLAN 20261212-09 — ROUTER & WEB LAB: Thêm thiết bị mới ở chế độ Whitelist (Ghép nối nhanh 3 phút & Nhập MAC thủ công)

- **Ngày lập**: 2026-12-12
- **Phân hệ**: `web-app/` (`static/index.html`, kiểm chứng API thực tế trên Xiaomi AX3000 `RA80`)
- **Phụ trách**: `router-api-specialist`, `web-lab-specialist`
- **Trạng thái**: ⏳ Chờ người dùng phê duyệt

---

## 1. Bối cảnh & Bài toán thực tế

Khi bật chế độ **Whitelist (`enable=1, model=1`)**, Router Xiaomi AX3000 từ chối kết nối Wi-Fi ngay ở tầng 802.11 đối với mọi MAC chưa có trong danh sách. Hệ quả:
- Thiết bị mới **không thể kết nối Wi-Fi** nên **không xuất hiện** trong `misystem/devicelist` hay `flist`.
- Người dùng không thể bấm gạt Toggle cho một thiết bị chưa từng hiển thị trong danh sách.

---

## 2. Xác minh hợp đồng API trên Router thật (`RA80 / 1.0.46`) trước khi triển khai Mobile

Theo nguyên tắc Swarm ("test trên Web Lab trước → đưa lên Mobile App sau"), cần xác minh 2 hành vi thực tế qua Web Lab (`http://127.0.0.1:8088`):

1. **Mở cửa tạm thời không làm mất danh sách Whitelist**:
   - Gọi `GET xqnetwork/set_wifi_macfilter?enable=0&model=1` (tắt tạm bộ lọc MAC) → kiểm tra `GET xqnetwork/wifi_macfilter_info?model=1` xác nhận mảng `macfilter` vẫn được router lưu nguyên vẹn.
   - Sau đó gọi lại `GET xqnetwork/set_wifi_macfilter?enable=1&model=1` → Whitelist kích hoạt lại tức thời với đầy đủ danh sách cũ + máy mới vừa thêm.
2. **Thêm MAC thủ công chưa từng kết nối**:
   - Gọi `GET xqnetwork/edit_device?mac=<AA:BB:CC:DD:EE:FF>&model=1&option=0&name=<TenMay>` → xác minh trả về `code: 0` và MAC xuất hiện trong `wifi_macfilter_info.macfilter`.

---

## 3. Tính năng bổ sung trên Web Lab (`web-app/static/index.html`)

Khi đang ở chế độ **Whitelist**, bổ sung nút **`+ Thêm máy mới`** cạnh thanh công cụ tab **Thiết bị (`#dev`)**, mở panel gọn gàng gồm **2 phương án song song**:

### Phương án A — Ghép nối nhanh (Mở cửa tạm thời 3 phút)
1. Bấm **Bắt đầu ghép nối (3 phút)**:
   - Chụp nhanh danh sách MAC hiện có trong Whitelist (`baselineWl`).
   - Gọi `set_wifi_macfilter?enable=0&model=1` để tạm mở cửa cho máy mới kết nối Wi-Fi.
   - Chạy bộ đếm ngược `03:00` và tự động quét `misystem/devicelist` mỗi 3 giây.
2. Bất kỳ thiết bị mới nào vừa vào Wi-Fi (chưa thuộc `baselineWl`) sẽ hiển thị nổi bật ngay trong khung ghép nối kèm nút **`+ Duyệt vào Whitelist`** (gọi `edit_device?mac=...&model=1&option=0&name=...`) và cảnh báo nếu dùng MAC ngẫu nhiên.
3. Bấm **`Khoá lại Whitelist`** (hoặc tự động khoá khi đồng hồ đếm về `00:00`) → gọi `set_wifi_macfilter?enable=1&model=1` rồi tải lại `loadDev()`.

### Phương án B — Nhập địa chỉ MAC thủ công (Không cần mở cửa Wi-Fi)
- Ô nhập **Địa chỉ MAC** (tự động chuẩn hoá `aabbcc112233`, `aa-bb-cc-11-22-33` → `AA:BB:CC:11:22:33`, validate regex 6 cặp hex) + ô **Tên thiết bị** (tuỳ chọn).
- Cảnh báo nhẹ nếu MAC nhập vào có bit LAA (MAC ngẫu nhiên).
- Bấm **`Thêm vào Whitelist`** → gọi thẳng `edit_device?mac=...&model=1&option=0&name=...` và làm mới danh sách.
- Toàn bộ dữ liệu render đi qua `esc(...)` để chống XSS tuyệt đối.

---

## 4. Kế hoạch kiểm chứng

1. `python -m py_compile web-app/router_client.py web-app/server.py` → PASS.
2. Thử nghiệm thực tế 2 luồng (mở/khoá tạm `enable=0 ↔ 1` và thêm/gỡ 1 MAC thử nghiệm) trên Router thật qua Web Lab.
