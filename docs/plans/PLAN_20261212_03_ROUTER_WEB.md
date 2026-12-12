# 📋 PLAN: Chuyển Đổi Chế Độ Blacklist ↔ Whitelist (Tự Động Đưa Thiết Bị Online Vào Whitelist) — Router API & Web Lab

- **Mã kế hoạch**: `PLAN_20261212_03_ROUTER_WEB`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `web-app/static/index.html` (và đồng bộ hợp đồng API Xiaomi AX3000 `RA80 / fw 1.0.46`)
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Hợp Đồng LuCI API Đã Xác Minh Trên Router Thật (`RA80 / 1.0.46`)

Đã kiểm chứng trực tiếp từ `/web/setting/safe` và `xqnetwork/wifi_macfilter_info`:
- Router duy trì **2 danh sách độc lập**:
  - `model = 0`: **Blacklist** — chặn các MAC nằm trong `macfilter`.
  - `model = 1`: **Whitelist** — **chỉ cho phép** các MAC nằm trong `macfilter` kết nối Wi-Fi (chặn triệt để thiết bị lạ và thiết bị tự đổi MAC ngẫu nhiên như OnePlus 13T / iPhone).
- Các endpoint (`GET` đúng chuẩn giao diện gốc RA80):
  1. Đọc danh sách theo chế độ: `GET /api/xqnetwork/wifi_macfilter_info?model=<0|1>`
     - Trả về `enable` (`0`/`1`), `model` (chế độ hiện đang kích hoạt), `macfilter` (danh sách MAC thuộc `model` yêu cầu).
  2. Thêm MAC vào danh sách: `GET /api/xqnetwork/edit_device?mac=<MAC>&model=<0|1>&option=0&name=<Tên>`
  3. Xóa MAC khỏi danh sách: `GET /api/xqnetwork/edit_device?mac=<MAC>&model=<0|1>&option=1`
  4. Chuyển & bật chế độ lọc: `GET /api/xqnetwork/set_wifi_macfilter?enable=1&model=<0|1>`

---

## 2. Quy Trình Chuyển Chế Độ An Toàn Tuyệt Đối (Chống Gián Đoạn & Chống Tự Khóa)

### 2.1. Chuyển `Blacklist (0) → Whitelist (1)`
1. **Lấy danh sách thiết bị đang online mới nhất** (`online == 1`) và đọc danh sách Whitelist hiện có (`wifi_macfilter_info?model=1`).
2. **Kiểm tra an toàn trước khi chạy**:
   - Nếu không có thiết bị nào online **và** Whitelist hiện tại cũng rỗng → **từ chối chuyển** để tránh tự khóa toàn mạng.
   - Hiện hộp thoại xác nhận hiển thị rõ **số lượng & tên các thiết bị đang online** sẽ được tự động thêm vào Whitelist, đồng thời nhắc ngắn nếu trong đó có máy đang bật **MAC ngẫu nhiên** (nên tắt Private Wi-Fi Address trên máy đó để giữ ổn định lâu dài).
3. **Thứ tự gọi API bắt buộc (Thêm trước — Bật sau)**:
   - **Bước A**: Với mỗi thiết bị đang `online == 1` chưa có trong Whitelist → gọi `GET xqnetwork/edit_device?mac=<MAC>&model=1&option=0&name=<Tên>`.
   - **Bước B (Xác minh)**: Gọi lại `GET xqnetwork/wifi_macfilter_info?model=1` kiểm tra `macfilter.length > 0`. Nếu rỗng (lỗi ghi) → **dừng ngay, KHÔNG bật `model=1`**.
   - **Bước C (Kích hoạt)**: Gọi `GET xqnetwork/set_wifi_macfilter?enable=1&model=1`.
   - Đợi 1.5s rồi reload danh sách thiết bị.

### 2.2. Chuyển `Whitelist (1) → Blacklist (0)`
- Hộp thoại xác nhận ngắn gọn → gọi `GET xqnetwork/set_wifi_macfilter?enable=1&model=0` (giữ nguyên danh sách Whitelist và Blacklist cũ trên router).

### 2.3. Chống tự khóa khi gỡ thiết bị ở chế độ Whitelist
- Khi đang ở chế độ Whitelist (`enable=1, model=1`), nếu danh sách Whitelist chỉ còn **1 thiết bị duy nhất**, chặn thao tác **Gỡ quyền** cuối cùng và nhắc chuyển về chế độ Blacklist trước.

---

## 3. Chi Tiết Nâng Cấp Web Lab (`web-app/static/index.html`)

1. **Thanh chuyển chế độ (Mode Switcher)** đặt ngay đầu tab **Thiết bị (`#dev`)**:
   - Hiển thị 2 nút dạng pill Liquid Glass:
     - `🚫 Blacklist (Chặn theo danh sách)`
     - `✅ Whitelist (Chỉ cho phép danh sách)`
   - Kèm trạng thái hiện tại và số lượng MAC trong danh sách đang kích hoạt.
2. **Nâng cấp `loadDev()`**:
   - Đọc `xqnetwork/wifi_macfilter_info` (lấy `enable`, `model` đang bật và `macfilter` của chế độ hiện tại).
   - Gắn cờ rõ ràng cho mỗi thiết bị:
     - Ở chế độ **Blacklist (`model=0`)**: `wifiBlocked = wfEnable && wfMacs.has(mac)`.
     - Ở chế độ **Whitelist (`model=1`)**: `whitelisted = wfMacs.has(mac)`.
3. **Giao diện thích ứng theo chế độ (`renderDev()`) & Toggle Switch chuyên nghiệp**:
   - **Thay nút chữ (`Chặn` / `Bỏ chặn` / `Cho phép` / `Gỡ quyền`) bằng Toggle Switch phong cách Apple HIG**:
     - Mỗi thiết bị hiển thị 1 **Toggle Switch thống nhất mang nghĩa "Cho phép Wi-Fi"** (`44×26px`, bo tròn viên thuốc, núm trượt đàn hồi `cubic-bezier(.34,1.56,.64,1)`):
       - **BẬT (🟢 Xanh `#34C759`)** = Thiết bị **được phép** kết nối Wi-Fi.
       - **TẮT (🔴 Đỏ mờ `rgba(255,69,58,.35)`)** = Thiết bị **bị chặn** kết nối Wi-Fi.
     - Tự động ánh xạ chuẩn theo chế độ hiện hành:
       - Ở **Blacklist (`model=0`)**: gạt **TẮT** → thêm vào Blacklist (`option=0`); gạt **BẬT** → xóa khỏi Blacklist (`option=1`).
       - Ở **Whitelist (`model=1`)**: gạt **BẬT** → thêm vào Whitelist (`option=0`); gạt **TẮT** → gỡ khỏi Whitelist (`option=1`, chặn gạt tắt thiết bị cuối cùng).
     - Chống bấm đúp: khóa tạm toggle (mờ nhẹ) trong lúc chờ router phản hồi; gạt TẮT có hộp thoại xác nhận, nếu bấm Huỷ thì trả toggle về trạng thái cũ.
     - Nút **Đổi tên** tinh gọn dạng icon `✎` đặt gọn bên cạnh toggle.
   - **Tab lọc thích ứng theo chế độ**:
     - **Chế độ Blacklist (`model=0`)**: `Tất cả`, `Đang online`, `🚫 Đang chặn (N)` (kèm nút **Bỏ chặn tất cả** khi ở tab Đang chặn).
     - **Chế độ Whitelist (`model=1`)**: `Tất cả`, `Đang online`, `✅ Được phép (N)`, `🚫 Chưa cho phép (M)` (kèm nút nhanh **+ Thêm máy đang online vào Whitelist** nếu còn máy online chưa có trong Whitelist).

---

## 4. Danh Sách Tệp Dự Kiến Tác Động

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `web-app/static/index.html` | `[Modify]` | Thêm thanh chuyển đổi Blacklist ↔ Whitelist, luồng tự động đưa toàn bộ thiết bị đang online vào Whitelist trước khi bật, thay nút chặn bằng Apple-style Toggle Switch chuyên nghiệp & bảo vệ chống tự khóa |

---

## 5. Kiểm Chứng Trên Web Lab Thật
- Smoke-test HTML/JS qua `http://127.0.0.1:8088`.
- Kiểm thử thực tế trên router `RA80 / 1.0.46`:
  1. Bấm chuyển `Blacklist → Whitelist` → xác nhận danh sách online được tự động thêm vào `macfilter (model=1)` trước khi bật `model=1`, không làm gián đoạn kết nối máy đang dùng.
  2. Gỡ 1 thiết bị thử nghiệm khỏi Whitelist → thiết bị bị đá khỏi Wi-Fi và không thể né bằng MAC ngẫu nhiên mới.
  3. Bấm chuyển lại `Whitelist → Blacklist` → quay về bình thường.
