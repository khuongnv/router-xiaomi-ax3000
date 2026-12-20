String formatDuration(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  if (s < 60) return '${s}s';
  final m = s ~/ 60;
  if (m < 60) return '${m}p';
  final h = m ~/ 60;
  final remM = m % 60;
  if (h < 24) return remM > 0 ? '${h}g ${remM}p' : '${h}g';
  final d = h ~/ 24;
  final remH = h % 24;
  return remH > 0 ? '${d}ng ${remH}g' : '${d}ng';
}

String formatCountdown(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = s % 60;
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${pad(h)}:${pad(m)}:${pad(sec)}';
}

int? computeRemainingSeconds(String? iso, DateTime now) {
  if (iso == null || iso.isEmpty) return null;
  final dt = DateTime.tryParse(iso)?.toUtc();
  if (dt == null) return null;
  final diff = dt.difference(now.toUtc()).inSeconds;
  return diff < 0 ? 0 : diff;
}

String formatRelativeIso(String? iso) {
  if (iso == null || iso.isEmpty) return 'Chưa rõ';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return 'Chưa rõ';
  final diff = DateTime.now().difference(dt);
  if (diff.inSeconds < 45) return 'Vừa xong';
  if (diff.inMinutes < 60) return '${diff.inMinutes}p trước';
  if (diff.inHours < 24) return '${diff.inHours}g trước';
  final d = dt.day.toString().padLeft(2, '0');
  final mo = dt.month.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final mi = dt.minute.toString().padLeft(2, '0');
  return '$d/$mo $h:$mi';
}

String formatFullDateTime(String? iso) {
  if (iso == null || iso.isEmpty) return '—';
  final dt = DateTime.tryParse(iso)?.toLocal();
  if (dt == null) return '—';
  final d = dt.day.toString().padLeft(2, '0');
  final mo = dt.month.toString().padLeft(2, '0');
  final h = dt.hour.toString().padLeft(2, '0');
  final mi = dt.minute.toString().padLeft(2, '0');
  final sc = dt.second.toString().padLeft(2, '0');
  return '$d/$mo/${dt.year} $h:$mi:$sc';
}

String eventTypeLabel(String eventType) {
  switch (eventType) {
    case 'online':
      return 'Kết nối lại';
    case 'offline':
      return 'Ngắt kết nối';
    case 'new_device':
      return 'Thiết bị mới (Hàng chờ)';
    case 'managed_approved':
      return 'Đưa vào quản lý';
    case 'timed_whitelist_granted':
      return 'Cấp phép có thời hạn';
    case 'timed_whitelist_extended':
      return 'Gia hạn thời gian';
    case 'timed_access_expired':
      return 'Hết giờ — Tự động chặn';
    case 'device_deleted':
      return 'Đã xóa khỏi danh sách';
    case 'blocked':
      return 'Đã chặn Wi-Fi';
    case 'unblocked':
      return 'Bỏ chặn Wi-Fi';
    case 'whitelisted':
      return 'Cấp phép Whitelist';
    case 'unwhitelisted':
      return 'Gỡ khỏi Whitelist';
    case 'renamed':
      return 'Đổi tên quản lý';
    default:
      return eventType;
  }
}

String operationActionLabel(String action) {
  switch (action) {
    case 'bootstrap_managed':
      return 'Khởi tạo DB';
    case 'approve_managed':
      return 'Thêm quản lý';
    case 'set_access_permanent':
      return 'Cấp phép vĩnh viễn';
    case 'set_access_timed':
      return 'Hẹn giờ Whitelist';
    case 'extend_access_timed':
      return 'Gia hạn hẹn giờ';
    case 'auto_expire_block':
      return 'Hết giờ — Tự chặn';
    case 'block_device':
      return 'Chặn Wi-Fi';
    case 'unblock_device':
      return 'Bỏ chặn';
    case 'rename_device':
      return 'Đổi tên';
    case 'delete_device':
      return 'Xóa thiết bị';
    case 'restore_deleted':
      return 'Khôi phục';
    case 'rescan':
      return 'Rescan Router';
    case 'reconcile_push_db':
      return 'Đẩy DB → Router';
    case 'reconcile_pull_router':
      return 'Cập nhật DB ← Router';
    case 'auto_reconcile':
      return 'Tự động đồng bộ DB → Router';
    case 'startup_recovery':
      return 'Tự khóa Whitelist sau khởi động lại';
    case 'switch_filter_mode':
      return 'Đổi chế độ lọc';
    case 'pairing_start':
      return 'Mở ghép nối';
    case 'pairing_stop':
      return 'Khóa ghép nối';
    default:
      return action;
  }
}

String _escapeWifiField(String val) => val.replaceAllMapped(RegExp(r'([\\;,:"])'), (m) => '\\${m[1]}');

String buildWifiQrPayload({
  required String ssid,
  required String password,
  String? encryption,
  bool hidden = false,
}) {
  final enc = (encryption ?? '').toLowerCase();
  final type = (password.isEmpty || enc == 'none' || enc == 'open')
      ? 'nopass'
      : (enc.contains('wep') ? 'WEP' : 'WPA');
  final s = _escapeWifiField(ssid.trim());
  final p = type == 'nopass' ? '' : _escapeWifiField(password);
  final h = hidden ? 'true' : 'false';
  return 'WIFI:T:$type;S:$s;P:$p;H:$h;;';
}
