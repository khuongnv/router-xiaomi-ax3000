# 📋 PLAN: Rà Soát & Khắc Phục Lỗi Chặn Thiết Bị Nhưng Vẫn Vào Mạng (Router API & Web Lab)

- **Mã kế hoạch**: `PLAN_20261212_01_ROUTER_WEB`
- **Ngày lập**: 2026-12-12
- **Phạm vi**: `web-app/tools/`, `web-app/static/index.html`, hợp đồng LuCI API cho Xiaomi AX3000 (RA80)
- **Trạng thái**: 🟠 Chờ người dùng phê duyệt (chưa sửa mã nguồn)

---

## 1. Phân Tích Nguyên Nhân Gốc Rễ (Root Cause Audit)

Qua rà soát mã nguồn hiện tại (`web-app/static/index.html` dòng 115–147 và `mobile-app/lib/ui/screens/devices_screen.dart` dòng 28–127) kết hợp đặc thù firmware **Xiaomi MiWiFi (AX3000 / RA80)**, có **2 nhóm nguyên nhân chính** khiến thiết bị đã hiện trạng thái `🚫 Đang chặn` nhưng thực tế vẫn truy cập mạng bình thường:

### 1.1. Thiếu sót trong cách gọi API & đọc trạng thái của mã nguồn hiện tại
1. **Chỉ gọi `xqsystem/set_mac_filter` (`wan=0`) mà chưa dùng Wi-Fi MAC Blacklist**:
   - Hiện tại nút **Chặn** chỉ gửi duy nhất:
     ```text
     POST /api/xqsystem/set_mac_filter  (mac=<MAC>, wan=0)
     ```
   - Trên Xiaomi AX3000 tồn tại **2 tầng chặn độc lập**:
     - **Tầng Firewall WAN (`xqsystem/set_mac_filter`, `wan=0`)**: chỉ thêm rule chặn gói tin ra WAN; thiết bị **vẫn bám sóng Wi-Fi**, vẫn giữ IP LAN và dễ bị lọt lưu lượng (xem mục 1.2).
     - **Tầng Wi-Fi Driver / Blacklist (`xqnetwork/set_wifi_macfilter` + `xqnetwork/edit_device`)**: chặn trực tiếp ở tầng 802.11, **ngắt kết nối Wi-Fi (deauth)** ngay lập tức và từ chối kết nối lại.
2. **Đọc thiếu trạng thái từ `xqnetwork/wifi_macfilter_info`**:
   - App đang gọi `xqnetwork/wifi_macfilter_info` chỉ để gộp thêm thiết bị từ `flist`, nhưng **bỏ qua** các trường kiểm soát quan trọng:
     - `enable`: công tắc bộ lọc MAC Wi-Fi đang **Bật** hay **Tắt**.
     - `model`: đang ở chế độ **Blacklist (`0`)** hay **Whitelist (`1`)**.
     - `macfilter` / `list`: danh sách MAC thực sự nằm trong bộ lọc Wi-Fi.
   - Hiện tại UI chỉ dựa vào `authority.wan === 0` để gán nhãn `🚫 Đang chặn`, không phản ánh việc thiết bị có bị đá khỏi Wi-Fi hay bộ lọc có đang thực sự kích hoạt không.
3. **Không chuẩn hóa chữ hoa/thường địa chỉ MAC khi so khớp**:
   - Các endpoint `misystem/devicelist`, `xqnetwork/wifi_macfilter_info`, `xqnetwork/wifi_connect_devices` có thể trả MAC khác định dạng (`aa:bb:...` vs `AA:BB:...`), làm lệch việc ghép tín hiệu sóng (`sig`) và trạng thái chặn.
4. **Không có bước kiểm chứng sau khi chặn**:
   - App chỉ kiểm tra `r.code === 0` là báo `✓ Thành công`, không kiểm tra các điều kiện mạng khiến `wan=0` mất tác dụng hoặc cảnh báo nếu thiết bị bị chặn vẫn tiếp tục online / có lưu lượng.

### 1.2. Nguyên nhân từ cơ chế firmware Xiaomi AX3000 & thiết bị khách
5. **Lọt qua IPv6 (IPv6 Bypass)** *(rất phổ biến tại Việt Nam — VNPT/Viettel/FPT đều cấp IPv6)*:
   - Nhiều bản firmware MiWiFi áp `wan=0` lên `iptables` (IPv4) nhưng **bỏ sót `ip6tables` (IPv6)**. Do đó thiết bị bị chặn vẫn xem YouTube, lướt Facebook, Google, TikTok bình thường qua IPv6!
6. **Router chạy ở chế độ AP Mode / Bridge / Mesh Node (`netmode != 0`)**:
   - Khi AX3000 không làm router định tuyến chính (modem nhà mạng cấp DHCP/NAT), rule `wan=0` hoàn toàn **vô tác dụng** vì gói tin đi thẳng cầu nối lớp 2 ra modem chính. Lúc này chỉ **Wi-Fi MAC Blacklist** (tầng không dây) mới chặn được thiết bị Wi-Fi.
7. **Địa chỉ MAC ngẫu nhiên (Private Wi-Fi Address / Randomized MAC)**:
   - iOS, Android, Windows mặc định bật MAC ngẫu nhiên (nhận diện qua **bit LAA — Locally Administered Address**: ký tự hex thứ 2 của octet đầu là `2`, `6`, `A`, `E`, ví dụ `x2:`, `x6:`, `xA:`, `xE:`).
   - Khi bị chặn MAC cũ, điện thoại có thể tự xoay sang MAC khác hoặc hiện thành một thiết bị thứ 2 và vào mạng lại bình thường.
8. **Kết nối đang mở (Conntrack / Hardware NAT / QUIC)**:
   - Nếu chỉ chặn WAN mà không đá thiết bị khỏi Wi-Fi, các phiên TCP/UDP/QUIC đã thiết lập trước đó có thể tiếp tục chạy thêm một khoảng thời gian cho tới khi hết phiên.

---

## 2. Kế Hoạch Triển Khai (Web Lab Trước — Xác Minh Trên Router Thật)

Tuân thủ nguyên tắc **"Test trên Web Lab trước -> Đưa lên Mobile App sau"** (`AGENTS.md`):

### Giai đoạn 1: Công cụ chẩn đoán chỉ đọc (`web-app/tools/diagnose_block.py`)
Tạo script **100% read-only (chỉ gọi GET, không ghi thay đổi vào router)** để người dùng chạy trực tiếp với router AX3000 thật và xác định chính xác nguyên nhân đang xảy ra:
- Gọi đồng thời các endpoint read-only:
  - `misystem/newstatus` -> kiểm tra `hardware`, `netmode` (Router mode vs AP/Repeater/Mesh mode).
  - `xqnetwork/get_ipv6` -> kiểm tra IPv6 có đang bật không.
  - `xqnetwork/wifi_macfilter_info` & `xqnetwork/macfilter_info` -> dump đầy đủ `enable`, `model`, `list`, `flist`, `macfilter`.
  - `misystem/devicelist` & `xqnetwork/wifi_connect_devices` -> đối chiếu các thiết bị có `authority.wan == 0` với danh sách đang online / có IP / có sóng Wi-Fi, đồng thời gắn cờ phát hiện **MAC ngẫu nhiên (bit LAA)**.
  - Đọc HTML/JS từ `/web/setting/safe` và `/web/home` (chỉ đọc) để trích xuất chính xác tên endpoint & tên tham số thực tế firmware AX3000 dùng cho `set_mac_filter`, `set_wifi_macfilter`, `edit_device` (tránh đoán sai tên tham số như `enable/on`, `model/type`, `option/add`).
- In ra báo cáo chẩn đoán ngắn gọn tiếng Việt + tùy chọn `--json` để lưu cấu trúc payload thật phục vụ bước triển khai tiếp theo.

### Giai đoạn 2: Nâng cấp Web Lab (`web-app/static/index.html`)
Sau khi xác nhận payload thật từ Giai đoạn 1:
1. **Chuẩn hóa dữ liệu thiết bị**:
   - Thêm hàm `normMac(m)` chuẩn hóa `UPPERCASE` khi ghép dữ liệu giữa `devicelist`, `wifi_macfilter_info`, `macfilter_info`, `wifi_connect_devices`.
   - Thêm hàm `isRandomMac(mac)` kiểm tra bit LAA (`parseInt(mac.slice(0,2), 16) & 2`).
   - Tách rõ 2 cờ trạng thái cho mỗi thiết bị:
     - `wanBlocked`: `authority.wan === 0`
     - `wifiBlocked`: thiết bị có mặt trong danh sách Wi-Fi Blacklist (khi `model == 0` và `enable == 1`).
2. **Banner chẩn đoán thông minh trên tab Thiết bị (`#dev`)**:
   - Hiển thị nhanh tình trạng ảnh hưởng tới chức năng chặn:
     - Chế độ mạng (`Router` / `⚠️ AP Mode — chặn WAN không có tác dụng, cần dùng Chặn Wi-Fi`).
     - Trạng thái `IPv6` (`⚠️ IPv6 đang bật — chặn WAN có thể bị lọt qua IPv6`).
     - Trạng thái bộ lọc Wi-Fi MAC Filter (`Đang bật Blacklist` / `Đang tắt` / `Đang ở chế độ Whitelist`).
   - Cảnh báo trực tiếp trên từng dòng thiết bị nếu `isRandomMac(mac)` là `true` (`⚠️ MAC ngẫu nhiên`).
3. **Cơ chế Chặn 2 mức & Gỡ chặn đồng bộ**:
   - Nút **Chặn toàn diện (Wi-Fi + Internet)** *(mặc định)*:
     - Đảm bảo Wi-Fi MAC Filter ở chế độ Blacklist đang bật (nếu đang ở Whitelist -> cảnh báo người dùng, **tuyệt đối không tự ý đổi từ Whitelist sang Blacklist** gây mất cấu hình whitelist).
     - Gọi đồng thời (theo đúng tham số đã xác minh từ Giai đoạn 1):
       1. Chặn WAN (`xqsystem/set_mac_filter`, `wan=0`).
       2. Thêm vào Wi-Fi Blacklist (`xqnetwork/edit_device` / `xqnetwork/set_wifi_macfilter`) để **đá văng khỏi sóng Wi-Fi ngay lập tức** (chặn triệt để cả IPv4, IPv6, kết nối đang mở và hoạt động cả ở AP Mode).
   - Giữ tùy chọn phụ **Chỉ chặn Internet (WAN)** cho thiết bị cắm dây LAN hoặc khi muốn giữ kết nối nội bộ LAN.
   - Nút **Bỏ chặn** và **Bỏ chặn tất cả**: gỡ đồng bộ cả WAN (`wan=1`) lẫn Wi-Fi Blacklist, sau đó reload và kiểm tra kết quả.

---

## 3. Danh Sách Tệp Dự Kiến Tác Động (Web Lab)

| Tệp | Hành động | Mô tả |
| :--- | :--- | :--- |
| `web-app/tools/diagnose_block.py` | `[Create]` | Script read-only chẩn đoán nguyên nhân lọt chặn & kiểm tra payload thật trên AX3000 |
| `web-app/static/index.html` | `[Modify]` | Chuẩn hóa MAC, banner chẩn đoán (AP/IPv6/MAC Filter), gắn nhãn MAC LAA, hỗ trợ Chặn toàn diện (Wi-Fi + WAN) & gỡ chặn đồng bộ |

---

## 4. Rủi Ro & Biện Pháp An Toàn
- **Nguy cơ tự khóa chính mình (Self-lockout)**: Kiểm tra cảnh báo nếu người dùng vô tình bấm chặn thiết bị đang online có khả năng là máy đang truy cập; tuyệt đối không tự chuyển chế độ `Whitelist -> Blacklist` nếu người dùng đang dùng Whitelist.
- **Khác biệt tham số giữa các bản firmware AX3000 (CN vs Global)**: Bắt buộc chạy `diagnose_block.py` trên router thật (hoặc xác minh qua Web Lab API Console) để chốt đúng tên tham số (`enable/model` vs `on/type`) trước khi đưa sang `mobile-app/`.
- **Kiểm chứng**:
  - Chạy `python -m py_compile` cho toàn bộ script Python.
  - Test thực tế trên `http://127.0.0.1:8088`: chặn 1 thiết bị thử nghiệm -> kiểm tra thiết bị bị ngắt Wi-Fi / không ping được IPv4 & IPv6 -> bấm Bỏ chặn -> thiết bị vào mạng lại bình thường.
