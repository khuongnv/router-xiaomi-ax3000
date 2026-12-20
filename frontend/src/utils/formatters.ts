export function formatSpeed(bytesPerSec: number): string {
  const n = Math.max(0, Number(bytesPerSec) || 0);
  if (n < 1024) return `${n} B/s`;
  if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB/s`;
  return `${(n / (1024 * 1024)).toFixed(2)} MB/s`;
}

export function formatBytes(bytes: number): string {
  const n = Math.max(0, Number(bytes) || 0);
  if (n < 1024) return `${n} B`;
  if (n < 1024 ** 2) return `${(n / 1024).toFixed(1)} KB`;
  if (n < 1024 ** 3) return `${(n / 1024 ** 2).toFixed(1)} MB`;
  return `${(n / 1024 ** 3).toFixed(2)} GB`;
}

export function formatDuration(seconds: number): string {
  const s = Math.max(0, Math.floor(Number(seconds) || 0));
  if (s < 60) return `${s}s`;
  const m = Math.floor(s / 60);
  if (m < 60) return `${m}p`;
  const h = Math.floor(m / 60);
  const remM = m % 60;
  if (h < 24) return remM > 0 ? `${h}g ${remM}p` : `${h}g`;
  const d = Math.floor(h / 24);
  const remH = h % 24;
  return remH > 0 ? `${d}ng ${remH}g` : `${d}ng`;
}

export function formatCountdown(seconds: number): string {
  const s = Math.max(0, Math.floor(seconds));
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  const pad = (n: number) => String(n).padStart(2, '0');
  return `${pad(h)}:${pad(m)}:${pad(sec)}`;
}

export function formatRelativeTime(iso: string | null | undefined): string {
  if (!iso) return 'Chưa rõ';
  const dt = new Date(iso);
  if (Number.isNaN(dt.getTime())) return 'Chưa rõ';
  const diffSec = Math.max(0, Math.floor((Date.now() - dt.getTime()) / 1000));
  if (diffSec < 45) return 'Vừa xong';
  if (diffSec < 3600) return `${Math.floor(diffSec / 60)} phút trước`;
  if (diffSec < 86400) return `${Math.floor(diffSec / 3600)} giờ trước`;
  return dt.toLocaleString('vi-VN', {
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit',
  });
}

export function formatDateTime(iso: string | null | undefined): string {
  if (!iso) return '—';
  const dt = new Date(iso);
  if (Number.isNaN(dt.getTime())) return '—';
  return dt.toLocaleString('vi-VN', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
    second: '2-digit',
  });
}

export function eventLabel(eventType: string): { label: string; tone: string } {
  switch (eventType) {
    case 'online':
      return { label: 'Kết nối lại', tone: 'good' };
    case 'offline':
      return { label: 'Ngắt kết nối', tone: '' };
    case 'new_device':
      return { label: 'Thiết bị mới (Hàng chờ)', tone: 'blue' };
    case 'managed_approved':
      return { label: 'Đưa vào quản lý', tone: 'good' };
    case 'timed_whitelist_granted':
      return { label: 'Cấp phép có thời hạn', tone: 'warn' };
    case 'timed_whitelist_extended':
      return { label: 'Gia hạn thời gian', tone: 'warn' };
    case 'timed_access_expired':
      return { label: 'Hết giờ — Tự động chặn', tone: 'danger' };
    case 'device_deleted':
      return { label: 'Đã xóa khỏi danh sách', tone: 'danger' };
    case 'blocked':
      return { label: 'Đã chặn Wi-Fi', tone: 'danger' };
    case 'unblocked':
      return { label: 'Bỏ chặn Wi-Fi', tone: 'good' };
    case 'whitelisted':
      return { label: 'Cấp phép Whitelist', tone: 'good' };
    case 'unwhitelisted':
      return { label: 'Gỡ khỏi Whitelist', tone: 'warn' };
    case 'renamed':
      return { label: 'Đổi tên quản lý', tone: 'accent' };
    default:
      return { label: eventType, tone: '' };
  }
}

export function operationActionLabel(action: string): { label: string; tone: string } {
  switch (action) {
    case 'bootstrap_managed':
      return { label: 'Khởi tạo DB', tone: 'blue' };
    case 'approve_managed':
      return { label: 'Thêm quản lý', tone: 'good' };
    case 'set_access_permanent':
      return { label: 'Cấp phép vĩnh viễn', tone: 'good' };
    case 'set_access_timed':
      return { label: 'Hẹn giờ Whitelist', tone: 'warn' };
    case 'extend_access_timed':
      return { label: 'Gia hạn hẹn giờ', tone: 'warn' };
    case 'auto_expire_block':
      return { label: 'Hết giờ — Tự chặn', tone: 'danger' };
    case 'block_device':
      return { label: 'Chặn Wi-Fi', tone: 'danger' };
    case 'unblock_device':
      return { label: 'Bỏ chặn', tone: 'good' };
    case 'rename_device':
      return { label: 'Đổi tên', tone: 'accent' };
    case 'delete_device':
      return { label: 'Xóa thiết bị', tone: 'danger' };
    case 'restore_deleted':
      return { label: 'Khôi phục', tone: 'blue' };
    case 'rescan':
      return { label: 'Rescan Router', tone: 'blue' };
    case 'reconcile_push_db':
      return { label: 'Đẩy DB → Router', tone: 'accent' };
    case 'reconcile_pull_router':
      return { label: 'Cập nhật DB ← Router', tone: 'blue' };
    case 'auto_reconcile':
      return { label: 'Tự đồng bộ DB → Router', tone: 'accent' };
    case 'startup_recovery':
      return { label: 'Khóa lại sau khởi động', tone: 'warn' };
    case 'switch_filter_mode':
      return { label: 'Đổi chế độ lọc', tone: 'warn' };
    case 'pairing_start':
      return { label: 'Mở ghép nối', tone: 'warn' };
    case 'pairing_stop':
      return { label: 'Khóa ghép nối', tone: 'good' };
    default:
      return { label: action, tone: '' };
  }
}
