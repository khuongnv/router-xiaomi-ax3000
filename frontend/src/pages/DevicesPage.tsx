import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowDownToLine,
  ArrowUpFromLine,
  CheckCircle2,
  Clock,
  Cpu,
  Edit3,
  Hourglass,
  Laptop,
  Monitor,
  MoreHorizontal,
  Plus,
  QrCode,
  RefreshCw,
  RotateCcw,
  Search,
  ShieldAlert,
  ShieldCheck,
  ShieldOff,
  Smartphone,
  Tablet,
  Timer,
  Trash2,
  Tv,
  Wifi,
  WifiOff,
  X,
} from 'lucide-react';
import { apiRequest } from '../api/client';
import { ConfirmModal } from '../components/ConfirmModal';
import { DeviceHistoryDrawer } from '../components/DeviceHistoryDrawer';
import { PairingQrModal, type PairingCandidateItem } from '../components/PairingQrModal';
import type {
  DeviceItem,
  DevicesSnapshot,
  OperationLog,
  PairingStatus,
  ReconcileResponse,
  RescanResponse,
} from '../types';
import {
  formatCountdown,
  formatDateTime,
  formatDuration,
  formatRelativeTime,
  operationActionLabel,
} from '../utils/formatters';

interface DevicesPageProps {
  onToast: (msg: string) => void;
}

type MainTab = 'managed' | 'pending' | 'operations';
type ManagedSubFilter = 'all' | 'online' | 'timed' | 'blocked';
type AllowMode = 'permanent' | 'timed' | 'blocked';

const DURATION_PRESETS = [
  { label: '30 phút', minutes: 30 },
  { label: '1 tiếng', minutes: 60 },
  { label: '2 tiếng', minutes: 120 },
  { label: '4 tiếng', minutes: 240 },
];

function computeLiveRemaining(expiresAt: string | null, nowMs: number): number | null {
  if (!expiresAt) return null;
  const target = Date.parse(expiresAt);
  if (Number.isNaN(target)) return null;
  return Math.max(0, Math.floor((target - nowMs) / 1000));
}

function renderSmartDeviceIcon(d: DeviceItem, isManaged: boolean, allowed: boolean, isTimedActive: boolean) {
  if (d.has_discrepancy) return <AlertTriangle size={16} strokeWidth={1.5} />;
  if (isManaged && !allowed) return <ShieldOff size={16} strokeWidth={1.5} />;
  if (isManaged && isTimedActive) return <Hourglass size={16} strokeWidth={1.5} />;

  const hay = `${d.display_name} ${d.origin_name} ${d.notes}`.toLowerCase();
  if (/(tivi|\btv\b|bravia|chromecast|firetv|appletv|smarttv)/.test(hay)) return <Tv size={16} strokeWidth={1.5} />;
  if (/(ipad|\bpad\b|tablet|\btab\b)/.test(hay)) return <Tablet size={16} strokeWidth={1.5} />;
  if (/(macbook|matebook|laptop|thinkpad|m1pro|m2|m3|m4|desktop|\bpc\b|imac|windows)/.test(hay)) {
    return <Laptop size={16} strokeWidth={1.5} />;
  }
  if (/(iphone|samsung|galaxy|oppo|vivo|oneplus|xiaomi|redmi|pixel|realme|huawei|phone|android)/.test(hay)) {
    return <Smartphone size={16} strokeWidth={1.5} />;
  }
  if (d.is_lan) return <Monitor size={16} strokeWidth={1.5} />;
  if (/(esp|camera|cam|iot|plug|bulb|robot|vacuum|watch)/.test(hay)) return <Cpu size={16} strokeWidth={1.5} />;
  return d.online ? <Wifi size={16} strokeWidth={1.5} /> : <WifiOff size={16} strokeWidth={1.5} />;
}

const SignalBars: React.FC<{ signal: number | null }> = ({ signal }) => {
  if (signal == null) return null;
  const pct = Math.max(0, Math.min(100, Math.round(signal)));
  const activeBars = pct >= 80 ? 4 : pct >= 55 ? 3 : pct >= 30 ? 2 : 1;
  const tone = pct >= 65 ? 'good' : pct >= 38 ? 'warn' : 'bad';
  const heights = [4, 6.5, 9, 11.5];
  return (
    <span className="signal-meter">
      <span className="sig-bars" aria-hidden="true">
        {heights.map((h, idx) => (
          <span
            key={idx}
            className={`sig-bar ${idx < activeBars ? `on ${tone}` : ''}`}
            style={{ height: h }}
          />
        ))}
      </span>
      <span>{pct}%</span>
    </span>
  );
};

export const DevicesPage: React.FC<DevicesPageProps> = ({ onToast }) => {
  const [snap, setSnap] = useState<DevicesSnapshot | null>(null);
  const [operations, setOperations] = useState<OperationLog[]>([]);
  const [opsLoading, setOpsLoading] = useState(false);

  const [loading, setLoading] = useState(true);
  const [syncingBg, setSyncingBg] = useState(false);
  const [rescanning, setRescanning] = useState(false);
  const [reconciling, setReconciling] = useState(false);
  const [busyMac, setBusyMac] = useState<string | null>(null);

  const [mainTab, setMainTab] = useState<MainTab>('managed');
  const [subFilter, setSubFilter] = useState<ManagedSubFilter>('all');
  const [query, setQuery] = useState('');
  const [nowMs, setNowMs] = useState(() => Date.now());

  const [historyDevice, setHistoryDevice] = useState<DeviceItem | null>(null);
  const [pairing, setPairing] = useState<PairingStatus | null>(null);
  const [pairingModalOpen, setPairingModalOpen] = useState(false);
  const [pairingScanning, setPairingScanning] = useState(false);
  const [moreMenuOpen, setMoreMenuOpen] = useState(false);

  // Rename + notes modal
  const [renameTarget, setRenameTarget] = useState<DeviceItem | null>(null);
  const [renameValue, setRenameValue] = useState('');
  const [renameNotes, setRenameNotes] = useState('');

  // Approve from Pending -> Managed modal
  const [approveTarget, setApproveTarget] = useState<DeviceItem | null>(null);
  const [approveName, setApproveName] = useState('');
  const [approveNotes, setApproveNotes] = useState('');
  const [approveMode, setApproveMode] = useState<AllowMode>('permanent');
  const [approveMinutes, setApproveMinutes] = useState(120);

  // Timed Whitelist / Access policy modal on Managed device
  const [timerTarget, setTimerTarget] = useState<DeviceItem | null>(null);
  const [timerMinutes, setTimerMinutes] = useState(120);
  const [timerExtend, setTimerExtend] = useState(false);

  // Add manual MAC modal
  const [manualOpen, setManualOpen] = useState(false);
  const [manualMac, setManualMac] = useState('');
  const [manualName, setManualName] = useState('');
  const [manualNotes, setManualNotes] = useState('');
  const [manualMode, setManualMode] = useState<AllowMode>('permanent');
  const [manualMinutes, setManualMinutes] = useState(120);

  // Confirmation modal
  const [confirmState, setConfirmState] = useState<{
    title: string;
    message: string;
    confirmText?: string;
    destructive?: boolean;
    action: () => Promise<void>;
  } | null>(null);
  const [confirmBusy, setConfirmBusy] = useState(false);

  /** Step 1: Instant load from SQLite DB (<5ms). */
  const loadFromDb = useCallback(async () => {
    try {
      const res = await apiRequest<DevicesSnapshot>('/api/v1/devices?source=db');
      setSnap(res);
      setPairing(res.diagnostics.pairing);
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không tải được dữ liệu từ SQLite.');
    } finally {
      setLoading(false);
    }
  }, [onToast]);

  /** Step 2: Silent background sync against Router -> only alerts if discrepancies or new MACs exist. */
  const syncWithRouterSilent = useCallback(async () => {
    setSyncingBg(true);
    try {
      const res = await apiRequest<RescanResponse>('/api/v1/devices/sync', { method: 'POST' });
      setSnap(res.snapshot);
      setPairing(res.snapshot.diagnostics.pairing);
      if (res.discrepancy_count > 0) {
        onToast(`Phát hiện ${res.discrepancy_count} sai lệch giữa SQLite và Router — xem cảnh báo phía trên.`);
      } else if (res.new_pending_count > 0) {
        onToast(`Phát hiện ${res.new_pending_count} MAC mới vào Hàng chờ.`);
      }
    } catch {
      // Keep showing DB data seamlessly if router is temporarily slow
    } finally {
      setSyncingBg(false);
    }
  }, [onToast]);

  const loadOperations = useCallback(async () => {
    setOpsLoading(true);
    try {
      const res = await apiRequest<{ operations: OperationLog[] }>('/api/v1/devices/operations?limit=150');
      setOperations(res.operations || []);
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không tải được lịch sử thao tác.');
    } finally {
      setOpsLoading(false);
    }
  }, [onToast]);

  // Initial DB-first load -> immediate silent background sync with Router
  useEffect(() => {
    loadFromDb().then(() => {
      syncWithRouterSilent();
    });
  }, [loadFromDb, syncWithRouterSilent]);

  // Load operation logs when switching to Operations tab
  useEffect(() => {
    if (mainTab === 'operations') {
      loadOperations();
    }
  }, [mainTab, loadOperations]);

  // 1-second live tick for device countdowns + pairing countdown
  const hasTimed = useMemo(
    () => (snap?.devices || []).some((d) => Boolean(d.access_expires_at) && d.desired_allowed),
    [snap],
  );
  const needsClockTick = hasTimed || Boolean(pairing?.active);
  const expiredSyncLockRef = useRef(false);

  useEffect(() => {
    if (!needsClockTick) return;
    const id = window.setInterval(() => {
      const t = Date.now();
      setNowMs(t);
      if (hasTimed) {
        const anyHitZero = (snap?.devices || []).some((d) => {
          if (!d.access_expires_at || !d.desired_allowed) return false;
          const rem = computeLiveRemaining(d.access_expires_at, t);
          return rem !== null && rem <= 0;
        });
        if (anyHitZero && !expiredSyncLockRef.current) {
          expiredSyncLockRef.current = true;
          window.setTimeout(() => {
            loadFromDb()
              .then(() => syncWithRouterSilent())
              .finally(() => {
                window.setTimeout(() => {
                  expiredSyncLockRef.current = false;
                }, 8000);
              });
          }, 1500);
        }
      }
    }, 1000);
    return () => window.clearInterval(id);
  }, [needsClockTick, hasTimed, snap, syncWithRouterSilent]);

  // Sequential non-overlapping pairing poll (every 5s AFTER previous request completes)
  const pollPairingOnce = useCallback(
    async (force = false) => {
      setPairingScanning(true);
      try {
        const st = await apiRequest<PairingStatus>(
          `/api/v1/devices/pairing/status${force ? '?force=true' : ''}`,
        );
        setPairing(st);
        if (!st.active) {
          setPairingModalOpen(false);
          syncWithRouterSilent();
        }
        return st;
      } catch {
        return null;
      } finally {
        setPairingScanning(false);
      }
    },
    [syncWithRouterSilent],
  );

  useEffect(() => {
    if (!pairing?.active) return;
    let cancelled = false;
    let timerId: number | undefined;
    const schedule = (delayMs: number) => {
      timerId = window.setTimeout(async () => {
        if (cancelled) return;
        const st = await pollPairingOnce(false);
        if (!cancelled && (st === null || st.active)) {
          schedule(5000);
        }
      }, delayMs);
    };
    schedule(2500);
    return () => {
      cancelled = true;
      if (timerId !== undefined) window.clearTimeout(timerId);
    };
  }, [pairing?.active, pollPairingOnce]);

  const livePairingSeconds = useMemo(() => {
    if (!pairing?.active) return 0;
    const live = computeLiveRemaining(pairing.expires_at, nowMs);
    return live !== null ? live : pairing.remaining_seconds;
  }, [pairing, nowMs]);

  const isWhitelist = snap?.diagnostics.is_whitelist_mode ?? true;
  const allDevices = snap?.devices ?? [];
  const discrepancies = snap?.discrepancies ?? [];

  const managedDevices = useMemo(
    () => allDevices.filter((d) => d.management_status === 'managed'),
    [allDevices],
  );
  const pendingDevices = useMemo(
    () => allDevices.filter((d) => d.management_status === 'pending'),
    [allDevices],
  );

  const managedStats = useMemo(() => {
    const onlineDevs = managedDevices.filter((d) => d.online);
    const timedDevs = managedDevices.filter((d) => Boolean(d.access_expires_at) && d.desired_allowed);
    const blocked = managedDevices.filter((d) => !d.desired_allowed).length;
    const band5g = onlineDevs.filter((d) => d.wifi_band === '5G').length;
    const band24g = onlineDevs.filter((d) => d.wifi_band === '2.4G').length;
    const lan = onlineDevs.filter((d) => d.is_lan).length;
    const offline = Math.max(0, managedDevices.length - onlineDevs.length);
    const pendingOnline = pendingDevices.filter((d) => d.online).length;
    const signalValues = onlineDevs.map((d) => d.signal).filter((s): s is number => s != null);
    const avgSignal =
      signalValues.length > 0 ? Math.round(signalValues.reduce((a, b) => a + b, 0) / signalValues.length) : null;
    let soonestRem: number | null = null;
    for (const td of timedDevs) {
      const rem = computeLiveRemaining(td.access_expires_at, nowMs);
      if (rem !== null && rem > 0 && (soonestRem === null || rem < soonestRem)) {
        soonestRem = rem;
      }
    }
    return {
      all: managedDevices.length,
      online: onlineDevs.length,
      offline,
      timed: timedDevs.length,
      blocked,
      band5g,
      band24g,
      lan,
      avgSignal,
      pendingOnline,
      soonestRem,
    };
  }, [managedDevices, pendingDevices, nowMs]);

  const filteredDevices = useMemo(() => {
    const base = mainTab === 'managed' ? managedDevices : pendingDevices;
    const q = query.trim().toLowerCase();
    return base.filter((d) => {
      if (mainTab === 'managed') {
        if (subFilter === 'online' && !d.online) return false;
        if (subFilter === 'timed' && !(Boolean(d.access_expires_at) && d.desired_allowed)) return false;
        if (subFilter === 'blocked' && d.desired_allowed) return false;
      }
      if (!q) return true;
      return (
        d.display_name.toLowerCase().includes(q) ||
        d.notes.toLowerCase().includes(q) ||
        d.mac.toLowerCase().includes(q) ||
        d.ips.some((ip) => ip.toLowerCase().includes(q))
      );
    });
  }, [mainTab, managedDevices, pendingDevices, subFilter, query]);

  const filteredOperations = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return operations;
    return operations.filter(
      (o) =>
        o.summary.toLowerCase().includes(q) ||
        o.target_name.toLowerCase().includes(q) ||
        o.target_mac.toLowerCase().includes(q) ||
        o.actor.toLowerCase().includes(q),
    );
  }, [operations, query]);

  const handleRescan = async () => {
    setRescanning(true);
    try {
      const res = await apiRequest<RescanResponse>('/api/v1/devices/rescan', { method: 'POST' });
      setSnap(res.snapshot);
      setPairing(res.snapshot.diagnostics.pairing);
      if (res.new_pending_count > 0) {
        onToast(`Phát hiện ${res.new_pending_count} MAC mới trong hàng chờ`);
        setMainTab('pending');
      } else if (res.discrepancy_count > 0) {
        onToast(`Phát hiện ${res.discrepancy_count} sai lệch giữa DB và Router`);
      } else {
        onToast(`Đã quét Router · ${res.snapshot.devices.length} thiết bị khớp dữ liệu`);
      }
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Quét lại Router thất bại.');
    } finally {
      setRescanning(false);
    }
  };

  const handleReconcile = async (strategy: 'push_db_to_router' | 'pull_router_to_db', mac?: string) => {
    setReconciling(true);
    try {
      const res = await apiRequest<ReconcileResponse>('/api/v1/devices/reconcile', {
        method: 'POST',
        body: JSON.stringify({ strategy, mac: mac || null }),
      });
      setSnap(res.snapshot);
      onToast(res.message);
      if (mainTab === 'operations') {
        loadOperations();
      }
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Đồng bộ sai lệch thất bại.');
    } finally {
      setReconciling(false);
    }
  };

  const runConfirmed = async () => {
    if (!confirmState) return;
    setConfirmBusy(true);
    try {
      await confirmState.action();
      setConfirmState(null);
      await loadFromDb();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Thao tác thất bại.');
    } finally {
      setConfirmBusy(false);
    }
  };

  const openApproveModal = (d: DeviceItem) => {
    setApproveTarget(d);
    setApproveName(d.display_name === d.mac ? '' : d.display_name);
    setApproveNotes(d.notes || '');
    setApproveMode('permanent');
    setApproveMinutes(120);
  };

  const handleApproveSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!approveTarget) return;
    setBusyMac(approveTarget.mac);
    try {
      const res = await apiRequest<{ message: string }>(
        `/api/v1/devices/${encodeURIComponent(approveTarget.mac)}/manage`,
        {
          method: 'POST',
          body: JSON.stringify({
            name: approveName.trim() || approveTarget.display_name,
            allow_mode: approveMode,
            duration_minutes: approveMode === 'timed' ? approveMinutes : null,
            notes: approveNotes.trim(),
          }),
        },
      );
      onToast(res.message);
      setApproveTarget(null);
      await loadFromDb();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Không thêm vào quản lý được.');
    } finally {
      setBusyMac(null);
    }
  };

  const openTimerModal = (d: DeviceItem, extendDefault = false) => {
    setTimerTarget(d);
    setTimerMinutes(120);
    setTimerExtend(extendDefault);
  };

  const handleTimerSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!timerTarget) return;
    setBusyMac(timerTarget.mac);
    try {
      const res = await apiRequest<{ message: string }>(
        `/api/v1/devices/${encodeURIComponent(timerTarget.mac)}/access`,
        {
          method: 'POST',
          body: JSON.stringify({
            mode: 'timed',
            duration_minutes: timerMinutes,
            extend: timerExtend,
          }),
        },
      );
      onToast(res.message);
      setTimerTarget(null);
      await loadFromDb();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Không thiết lập hẹn giờ được.');
    } finally {
      setBusyMac(null);
    }
  };

  const handleQuickPolicy = (d: DeviceItem, targetMode: 'permanent' | 'blocked') => {
    const isBlocking = targetMode === 'blocked';
    setConfirmState({
      title: isBlocking ? 'Chặn truy cập Wi-Fi' : 'Cho phép vĩnh viễn (Whitelist)',
      message: isBlocking
        ? `Chặn "${d.display_name}" (${d.mac}) khỏi Wi-Fi ngay? Thiết bị vẫn lưu trong Đang quản lý (SQLite) để mở lại bất cứ lúc nào.`
        : `Cho phép "${d.display_name}" truy cập Wi-Fi không giới hạn thời gian?`,
      confirmText: isBlocking ? 'Chặn ngay' : 'Cho phép vĩnh viễn',
      destructive: isBlocking,
      action: async () => {
        setBusyMac(d.mac);
        try {
          const res = await apiRequest<{ message: string }>(
            `/api/v1/devices/${encodeURIComponent(d.mac)}/access`,
            {
              method: 'POST',
              body: JSON.stringify({ mode: targetMode }),
            },
          );
          onToast(res.message);
        } finally {
          setBusyMac(null);
        }
      },
    });
  };

  const handleDeleteDevice = (d: DeviceItem) => {
    const fromManaged = d.management_status === 'managed';
    setConfirmState({
      title: fromManaged ? 'Xóa khỏi danh sách quản lý' : 'Xóa khỏi hàng chờ',
      message: fromManaged
        ? `Xóa "${d.display_name}" (${d.mac}) khỏi danh sách quản lý? Nếu đang trong Whitelist, thiết bị cũng sẽ bị gỡ quyền truy cập.`
        : `Xóa MAC "${d.display_name}" (${d.mac}) khỏi hàng chờ?`,
      confirmText: 'Xóa thiết bị',
      destructive: true,
      action: async () => {
        setBusyMac(d.mac);
        try {
          const res = await apiRequest<{ message: string }>(`/api/v1/devices/${encodeURIComponent(d.mac)}`, {
            method: 'DELETE',
          });
          onToast(res.message);
        } finally {
          setBusyMac(null);
        }
      },
    });
  };

  const handleRenameSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!renameTarget || !renameValue.trim()) return;
    try {
      await apiRequest(`/api/v1/devices/${encodeURIComponent(renameTarget.mac)}`, {
        method: 'PATCH',
        body: JSON.stringify({ name: renameValue.trim(), notes: renameNotes.trim() }),
      });
      onToast(`Đã cập nhật tên "${renameValue.trim()}".`);
      setRenameTarget(null);
      await loadFromDb();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Đổi tên thất bại.');
    }
  };

  const handleAddManual = async (e: React.FormEvent) => {
    e.preventDefault();
    try {
      const res = await apiRequest<{ message: string }>('/api/v1/devices/manual', {
        method: 'POST',
        body: JSON.stringify({
          mac: manualMac.trim(),
          name: manualName.trim(),
          allow_mode: manualMode,
          duration_minutes: manualMode === 'timed' ? manualMinutes : null,
          notes: manualNotes.trim(),
        }),
      });
      onToast(res.message || 'Đã thêm MAC vào danh sách quản lý.');
      setManualOpen(false);
      setManualMac('');
      setManualName('');
      setManualNotes('');
      setMainTab('managed');
      await loadFromDb();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Không thêm được MAC.');
    }
  };

  const handleSwitchMode = () => {
    const targetMode = isWhitelist ? 'blacklist' : 'whitelist';
    setConfirmState({
      title: targetMode === 'whitelist' ? 'Bật chế độ Whitelist (Khuyến nghị)' : 'Chuyển sang Blacklist',
      message:
        targetMode === 'whitelist'
          ? 'Router sẽ chỉ cho phép các thiết bị trong danh sách Whitelist kết nối. Các thiết bị đang online sẽ được tự động bảo vệ.'
          : 'Chuyển sang Blacklist cho phép mọi thiết bị biết mật khẩu Wi-Fi kết nối trừ các thiết bị bị chặn.',
      confirmText: targetMode === 'whitelist' ? 'Bật Whitelist' : 'Chuyển Blacklist',
      action: async () => {
        const res = await apiRequest<{ ok: boolean; message: string }>('/api/v1/devices/filter-mode', {
          method: 'POST',
          body: JSON.stringify({ mode: targetMode }),
        });
        onToast(res.message);
      },
    });
  };

  const handleStartPairing = async () => {
    if (pairing?.active) {
      setPairingModalOpen(true);
      return;
    }
    try {
      const res = await apiRequest<PairingStatus>('/api/v1/devices/pairing/start', {
        method: 'POST',
        body: JSON.stringify({ duration_seconds: 300 }),
      });
      setPairing(res);
      setPairingModalOpen(true);
      onToast('Đã mở cửa ghép nối 5 phút kèm mã QR Wi-Fi — tự khóa lại khi hết giờ.');
      await loadFromDb();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không bật được chế độ ghép nối.');
    }
  };

  const handleStopPairing = async () => {
    try {
      await apiRequest('/api/v1/devices/pairing/stop', { method: 'POST' });
      setPairing({ active: false, remaining_seconds: 0, expires_at: null });
      setPairingModalOpen(false);
      onToast('Đã khóa lại chế độ Whitelist.');
      await syncWithRouterSilent();
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không dừng được chế độ ghép nối.');
    }
  };

  const candidateToDeviceItem = (c: PairingCandidateItem): DeviceItem => ({
    mac: c.mac,
    name: c.name,
    origin_name: c.origin_name,
    display_name: c.display_name,
    notes: '',
    ips: c.ips,
    online: true,
    is_lan: false,
    wan_blocked: false,
    wifi_blocked: false,
    is_blocked: false,
    whitelisted: false,
    desired_allowed: false,
    router_whitelisted: false,
    has_discrepancy: false,
    discrepancy_type: null,
    discrepancy_message: null,
    is_cleanable: false,
    is_randomized_mac: c.is_randomized_mac,
    wifi_band: 'Wi-Fi',
    signal: null,
    session_seconds: 0,
    first_seen_at: null,
    last_seen_at: null,
    last_offline_at: null,
    total_online_seconds: 0,
    management_status: 'pending',
    managed_at: null,
    access_expires_at: null,
    access_remaining_seconds: null,
  });

  const handleQuickAllow2Hours = async (c: PairingCandidateItem) => {
    setBusyMac(c.mac);
    try {
      const res = await apiRequest<{ message: string }>(`/api/v1/devices/${encodeURIComponent(c.mac)}/manage`, {
        method: 'POST',
        body: JSON.stringify({
          name: c.display_name,
          allow_mode: 'timed',
          duration_minutes: 120,
        }),
      });
      onToast(res.message);
      setPairing((prev) =>
        prev ? { ...prev, candidates: (prev.candidates || []).filter((x) => x.mac !== c.mac) } : prev,
      );
      await loadFromDb();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Không cấp phép nhanh được.');
    } finally {
      setBusyMac(null);
    }
  };

  return (
    <div className="stack" style={{ gap: 20 }}>
      {/* Quiet Page Header */}
      <div className="page-header">
        <div style={{ minWidth: 0 }}>
          <h2 className="page-title">Thiết bị</h2>
          <div className="status-line">
            {syncingBg ? (
              <span className="status-item">
                <RefreshCw size={14} strokeWidth={1.5} className="spin" />
                <span>Đang đối soát Router</span>
              </span>
            ) : snap?.diagnostics.router_reachable === false ? (
              <span
                className="status-item"
                style={{ color: 'var(--warn)' }}
                title={snap.diagnostics.last_sync_error || 'Router tạm mất kết nối'}
              >
                <span className="sig-dot warn" />
                <span>Router tạm bận · Dùng dữ liệu cục bộ</span>
              </span>
            ) : discrepancies.length > 0 ? (
              <span className="status-item" style={{ color: 'var(--danger)' }}>
                <span className="sig-dot danger" />
                <span>{discrepancies.length} mục lệch Router</span>
              </span>
            ) : (
              <span className="status-item">
                <span className="sig-dot good" />
                <span>Khớp Router · {formatRelativeTime(snap?.synced_at)}</span>
              </span>
            )}
            <span className="desktop-only" style={{ color: 'var(--text-tertiary)' }}>
              ·
            </span>
            <span className="status-item desktop-only" style={{ color: 'var(--text-tertiary)' }}>
              Chế độ {isWhitelist ? 'Whitelist' : 'Blacklist'}
            </span>
          </div>
        </div>

        <div className="quick-actions">
          <button
            className={`btn ${pairing?.active ? 'btn-accent' : 'btn-primary'}`}
            onClick={handleStartPairing}
          >
            <QrCode size={16} strokeWidth={1.5} />
            <span>{pairing?.active ? `Ghép nối ${formatCountdown(livePairingSeconds)}` : 'Ghép nối QR'}</span>
          </button>

          <button className="btn" onClick={handleRescan} disabled={rescanning}>
            <RefreshCw size={16} strokeWidth={1.5} className={rescanning ? 'spin' : ''} />
            <span>{rescanning ? 'Đang quét' : 'Quét lại'}</span>
          </button>

          <div className="menu-wrap">
            <button
              className="btn btn-icon"
              onClick={() => setMoreMenuOpen((v) => !v)}
              aria-label="Tùy chọn"
              title="Tùy chọn"
            >
              <MoreHorizontal size={16} strokeWidth={1.5} />
            </button>
            {moreMenuOpen && (
              <>
                <div
                  style={{ position: 'fixed', inset: 0, zIndex: 50 }}
                  onClick={() => setMoreMenuOpen(false)}
                />
                <div className="menu-popover">
                  <button
                    className="menu-item"
                    onClick={() => {
                      setMoreMenuOpen(false);
                      setManualOpen(true);
                    }}
                  >
                    <Plus size={16} strokeWidth={1.5} style={{ color: 'var(--text-secondary)' }} />
                    <span>Thêm MAC thủ công</span>
                  </button>
                  <button
                    className="menu-item"
                    onClick={() => {
                      setMoreMenuOpen(false);
                      handleSwitchMode();
                    }}
                  >
                    {isWhitelist ? (
                      <ShieldCheck size={16} strokeWidth={1.5} style={{ color: 'var(--text-secondary)' }} />
                    ) : (
                      <ShieldAlert size={16} strokeWidth={1.5} style={{ color: 'var(--text-secondary)' }} />
                    )}
                    <span>{isWhitelist ? 'Đang bật Whitelist' : 'Chuyển sang Whitelist'}</span>
                  </button>
                  {snap && snap.deleted_count > 0 && (
                    <button
                      className="menu-item"
                      onClick={async () => {
                        setMoreMenuOpen(false);
                        const r = await apiRequest<{ restored_count: number }>('/api/v1/devices/restore-deleted', {
                          method: 'POST',
                        });
                        onToast(`Đã khôi phục ${r.restored_count} thiết bị về hàng chờ`);
                        setMainTab('pending');
                        loadFromDb();
                      }}
                    >
                      <RotateCcw size={16} strokeWidth={1.5} style={{ color: 'var(--text-secondary)' }} />
                      <span>Khôi phục đã xóa ({snap.deleted_count})</span>
                    </button>
                  )}
                </div>
              </>
            )}
          </div>
        </div>
      </div>

      {/* Stat Strip: Pure Disciplined Numbers (No icons, glows, or filler bars) */}
      <div className="stat-grid">
        <button
          type="button"
          className={`stat-card ${mainTab === 'managed' && subFilter === 'online' ? 'active' : ''}`}
          onClick={() => {
            setMainTab('managed');
            setSubFilter((cur) => (mainTab === 'managed' && cur === 'online' ? 'all' : 'online'));
          }}
        >
          <span className="stat-label">
            <span>Đang trực tuyến</span>
            <span className="sig-dot good" />
          </span>
          <div className="stat-value-row">
            <span className="stat-value">{managedStats.online}</span>
            <span className="stat-denom">/ {managedStats.all} quản lý</span>
          </div>
          <span className="stat-delta">
            {managedStats.avgSignal != null
              ? `Tín hiệu trung bình ${managedStats.avgSignal}%`
              : `${managedStats.offline} đang ngoại tuyến`}
          </span>
        </button>

        <button
          type="button"
          className={`stat-card ${mainTab === 'managed' && subFilter === 'timed' ? 'active' : ''}`}
          onClick={() => {
            setMainTab('managed');
            setSubFilter((cur) => (mainTab === 'managed' && cur === 'timed' ? 'all' : 'timed'));
          }}
        >
          <span className="stat-label">
            <span>Cấp phép hẹn giờ</span>
            {managedStats.timed > 0 && <span className="sig-dot accent" />}
          </span>
          <div className="stat-value-row">
            <span className="stat-value">{managedStats.timed}</span>
          </div>
          <span className="stat-delta">
            {managedStats.soonestRem !== null ? (
              <span className="mono" style={{ color: 'var(--accent)' }}>
                Sắp hết {formatCountdown(managedStats.soonestRem)}
              </span>
            ) : (
              'Tự chặn khi đếm về 0'
            )}
          </span>
        </button>

        <button
          type="button"
          className={`stat-card ${mainTab === 'managed' && subFilter === 'blocked' ? 'active' : ''}`}
          onClick={() => {
            setMainTab('managed');
            setSubFilter((cur) => (mainTab === 'managed' && cur === 'blocked' ? 'all' : 'blocked'));
          }}
        >
          <span className="stat-label">
            <span>Đang chặn</span>
            {managedStats.blocked > 0 && <span className="sig-dot danger" />}
          </span>
          <div className="stat-value-row">
            <span className="stat-value">{managedStats.blocked}</span>
          </div>
          <span className="stat-delta">Ngoài danh sách trắng</span>
        </button>

        <button
          type="button"
          className={`stat-card ${mainTab === 'pending' ? 'active' : ''}`}
          onClick={() => setMainTab(mainTab === 'pending' ? 'managed' : 'pending')}
        >
          <span className="stat-label">
            <span>Hàng chờ duyệt</span>
            {managedStats.pendingOnline > 0 && <span className="sig-dot blue" />}
          </span>
          <div className="stat-value-row">
            <span className="stat-value">{pendingDevices.length}</span>
          </div>
          <span className="stat-delta">
            {managedStats.pendingOnline > 0
              ? `${managedStats.pendingOnline} MAC đang kết nối`
              : 'Chưa đưa vào quản lý'}
          </span>
        </button>
      </div>

      {/* Moment 1: Live Wi-Fi Band Spectrum Distribution */}
      {mainTab === 'managed' && managedStats.all > 0 && (
        <div className="spectrum-card">
          <div className="spectrum-head">
            <span className="spectrum-title">Phân bố băng tần đang quản lý</span>
            <span className="spectrum-summary mono">
              {managedStats.online}/{managedStats.all} trực tuyến
              {managedStats.avgSignal != null ? ` · TB ${managedStats.avgSignal}%` : ''}
            </span>
          </div>
          <div className="spectrum-bar" aria-label="Phân bố băng tần">
            {managedStats.band5g > 0 && (
              <div
                className="spectrum-seg band-5g"
                style={{ width: `${(managedStats.band5g / managedStats.all) * 100}%` }}
                title={`5 GHz: ${managedStats.band5g}`}
              />
            )}
            {managedStats.band24g > 0 && (
              <div
                className="spectrum-seg band-24g"
                style={{ width: `${(managedStats.band24g / managedStats.all) * 100}%` }}
                title={`2.4 GHz: ${managedStats.band24g}`}
              />
            )}
            {managedStats.lan > 0 && (
              <div
                className="spectrum-seg band-lan"
                style={{ width: `${(managedStats.lan / managedStats.all) * 100}%` }}
                title={`LAN: ${managedStats.lan}`}
              />
            )}
            {managedStats.offline > 0 && (
              <div
                className="spectrum-seg band-off"
                style={{ width: `${(managedStats.offline / managedStats.all) * 100}%` }}
                title={`Ngoại tuyến: ${managedStats.offline}`}
              />
            )}
          </div>
          <div className="spectrum-legend">
            <span className="spectrum-legend-item">
              <span className="sig-dot blue" />
              <span>5 GHz</span>
              <strong className="mono">{managedStats.band5g}</strong>
            </span>
            <span className="spectrum-legend-item">
              <span className="sig-dot accent" />
              <span>2.4 GHz</span>
              <strong className="mono">{managedStats.band24g}</strong>
            </span>
            {managedStats.lan > 0 && (
              <span className="spectrum-legend-item">
                <span className="sig-dot good" />
                <span>LAN</span>
                <strong className="mono">{managedStats.lan}</strong>
              </span>
            )}
            <span className="spectrum-legend-item">
              <span className="sig-dot" />
              <span>Ngoại tuyến</span>
              <strong className="mono">{managedStats.offline}</strong>
            </span>
          </div>
        </div>
      )}

      {/* Discrepancy / Drift Alert Banner */}
      {discrepancies.length > 0 && (
        <div className="alert-banner">
          <div className="row-wrap">
            <AlertTriangle size={16} strokeWidth={1.5} style={{ color: 'var(--danger)' }} />
            <div style={{ flex: 1, minWidth: 200 }}>
              <div style={{ fontSize: 14, fontWeight: 500 }}>
                Phát hiện {discrepancies.length} sai lệch giữa cơ sở dữ liệu và Router Xiaomi AX3000
              </div>
              <div style={{ fontSize: 12, color: 'var(--text-secondary)', marginTop: 2 }}>
                Chọn hướng đồng bộ để đưa cấu hình về cùng một trạng thái
              </div>
            </div>
            <div className="row-wrap">
              <button
                className="btn btn-sm btn-primary"
                disabled={reconciling}
                onClick={() => handleReconcile('push_db_to_router')}
              >
                <ArrowUpFromLine size={16} strokeWidth={1.5} /> Đẩy DB → Router
              </button>
              <button
                className="btn btn-sm"
                disabled={reconciling}
                onClick={() => handleReconcile('pull_router_to_db')}
              >
                <ArrowDownToLine size={16} strokeWidth={1.5} /> Cập nhật DB ← Router
              </button>
            </div>
          </div>

          <div className="stack" style={{ gap: 8 }}>
            {discrepancies.map((item) => (
              <div key={item.id} className="drift-item-row">
                <div style={{ flex: 1, minWidth: 200 }}>
                  <div>{item.message}</div>
                  <div style={{ fontSize: 12, color: 'var(--text-tertiary)', marginTop: 2 }}>
                    DB: {item.db_state} · Router: {item.router_state}
                  </div>
                </div>
                {item.mac !== 'ROUTER' && (
                  <div className="row">
                    <button
                      className="btn btn-sm"
                      disabled={reconciling}
                      onClick={() => handleReconcile('push_db_to_router', item.mac)}
                    >
                      Theo DB
                    </button>
                    <button
                      className="btn btn-sm"
                      disabled={reconciling}
                      onClick={() => handleReconcile('pull_router_to_db', item.mac)}
                    >
                      Theo Router
                    </button>
                  </div>
                )}
              </div>
            ))}
          </div>
        </div>
      )}

      {/* Active Pairing Mode Banner */}
      {pairing?.active && (
        <div className="pairing-banner">
          <div className="row-wrap">
            <span className="status-item" style={{ fontSize: 13, fontWeight: 500 }}>
              <span className="sig-dot accent" />
              <span>Đang mở ghép nối</span>
              <span className="mono" style={{ color: 'var(--accent)' }}>
                {formatCountdown(livePairingSeconds)}
              </span>
            </span>
            <span style={{ fontSize: 13, color: 'var(--text-secondary)' }}>
              Mở mã QR cho thiết bị mới kết nối và duyệt trực tiếp
            </span>
            <div className="spacer" />
            <button className="btn btn-sm btn-primary" onClick={() => setPairingModalOpen(true)}>
              <QrCode size={16} strokeWidth={1.5} /> Mở QR ({(pairing.candidates || []).length})
            </button>
            <button className="btn btn-sm btn-danger" onClick={handleStopPairing}>
              Khóa Whitelist
            </button>
          </div>
          {(pairing.candidates || []).length > 0 && (
            <div className="stack" style={{ gap: 8 }}>
              {pairing.candidates!.map((c) => (
                <div key={c.mac} className="drift-item-row">
                  <div>
                    <div style={{ fontWeight: 500 }}>{c.display_name}</div>
                    <div className="mono" style={{ fontSize: 12, color: 'var(--text-tertiary)' }}>
                      {c.mac} {c.ips[0] ? `· ${c.ips[0]}` : ''}
                    </div>
                  </div>
                  <div className="row">
                    <button
                      className="btn btn-sm btn-warn"
                      disabled={busyMac === c.mac}
                      onClick={() => handleQuickAllow2Hours(c)}
                    >
                      <Timer size={16} strokeWidth={1.5} /> 2 giờ
                    </button>
                    <button
                      className="btn btn-sm btn-primary"
                      onClick={() => openApproveModal(candidateToDeviceItem(c))}
                    >
                      <CheckCircle2 size={16} strokeWidth={1.5} /> Quản lý
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Unified Toolbar: Segmented Tabs + Search */}
      <div className="stack" style={{ gap: 12 }}>
        <div className="toolbar-row">
          <div className="filter-bar">
            <button
              className={`filter-tab ${mainTab === 'managed' ? 'active' : ''}`}
              onClick={() => setMainTab('managed')}
            >
              <span>Quản lý</span>
              <span className="tab-count">{managedDevices.length}</span>
            </button>

            <button
              className={`filter-tab ${mainTab === 'pending' ? 'active' : ''}`}
              onClick={() => setMainTab('pending')}
            >
              <span>Hàng chờ</span>
              <span className={`tab-count ${pendingDevices.length > 0 ? 'accent' : ''}`}>
                {pendingDevices.length}
              </span>
            </button>

            <button
              className={`filter-tab ${mainTab === 'operations' ? 'active' : ''}`}
              onClick={() => setMainTab('operations')}
            >
              <span>Nhật ký</span>
            </button>
          </div>

          <div className="search-wrap">
            <Search
              size={16}
              strokeWidth={1.5}
              style={{ position: 'absolute', left: 12, color: 'var(--text-tertiary)', pointerEvents: 'none' }}
            />
            <input
              className="input"
              style={{ paddingLeft: 36, paddingRight: query ? 36 : 12 }}
              placeholder={mainTab === 'operations' ? 'Tìm nhật ký' : 'Tìm thiết bị'}
              value={query}
              onChange={(e) => setQuery(e.target.value)}
            />
            {query && (
              <button
                type="button"
                className="search-clear"
                onClick={() => setQuery('')}
                aria-label="Xóa tìm kiếm"
              >
                <X size={14} strokeWidth={1.5} />
              </button>
            )}
          </div>
        </div>

        {/* Sub-filters for Managed tab */}
        {mainTab === 'managed' && (
          <div className="sub-pills">
            <button className={`sub-pill ${subFilter === 'all' ? 'active' : ''}`} onClick={() => setSubFilter('all')}>
              <span>Tất cả</span>
              <span className="tab-count">{managedStats.all}</span>
            </button>
            <button
              className={`sub-pill ${subFilter === 'online' ? 'active' : ''}`}
              onClick={() => setSubFilter('online')}
            >
              <span>Trực tuyến</span>
              <span className="tab-count">{managedStats.online}</span>
            </button>
            <button
              className={`sub-pill ${subFilter === 'timed' ? 'active' : ''}`}
              onClick={() => setSubFilter('timed')}
            >
              <span>Hẹn giờ</span>
              <span className="tab-count">{managedStats.timed}</span>
            </button>
            <button
              className={`sub-pill ${subFilter === 'blocked' ? 'active' : ''}`}
              onClick={() => setSubFilter('blocked')}
            >
              <span>Đang chặn</span>
              <span className="tab-count">{managedStats.blocked}</span>
            </button>
          </div>
        )}
      </div>

      {/* Tab 3: Operation Logs */}
      {mainTab === 'operations' ? (
        <div className="stack" style={{ gap: 12 }}>
          <div className="row">
            <span style={{ fontSize: 13, color: 'var(--text-secondary)' }}>
              {filteredOperations.length} bản ghi gần nhất
            </span>
            <div className="spacer" />
            <button className="btn btn-sm" onClick={loadOperations} disabled={opsLoading}>
              <RefreshCw size={16} strokeWidth={1.5} className={opsLoading ? 'spin' : ''} /> Làm mới
            </button>
          </div>

          {opsLoading ? (
            <div className="surface-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
              Đang tải nhật ký...
            </div>
          ) : filteredOperations.length === 0 ? (
            <div className="surface-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
              Chưa có bản ghi thao tác nào
            </div>
          ) : (
            <>
              {/* Mobile Log Cards */}
              <div className="mobile-only stack" style={{ gap: 8, width: '100%' }}>
                {filteredOperations.map((op) => {
                  const meta = operationActionLabel(op.action);
                  return (
                    <div
                      key={op.id}
                      className="surface-card"
                      style={{ padding: 14, display: 'flex', flexDirection: 'column', gap: 6 }}
                    >
                      <div className="row">
                        <span className={`pill ${meta.tone}`}>{meta.label}</span>
                        <div className="spacer" />
                        <span style={{ fontSize: 12, color: 'var(--text-tertiary)' }}>
                          {formatRelativeTime(op.created_at)}
                        </span>
                      </div>
                      <div style={{ fontSize: 13, lineHeight: 1.45 }}>{op.summary}</div>
                      <div className="row" style={{ fontSize: 12, color: 'var(--text-tertiary)' }}>
                        <span className="mono">{op.target_mac || 'ROUTER'}</span>
                        <div className="spacer" />
                        <span>{op.actor}</span>
                      </div>
                    </div>
                  );
                })}
              </div>

              {/* Desktop Table */}
              <div className="device-list-panel desktop-only" style={{ width: '100%' }}>
                <div className="table-wrap" style={{ width: '100%' }}>
                  <table>
                    <thead>
                      <tr>
                        <th>Thời gian</th>
                        <th>Thao tác</th>
                        <th>Nội dung</th>
                        <th>Địa chỉ MAC</th>
                        <th>Thực hiện</th>
                      </tr>
                    </thead>
                    <tbody>
                      {filteredOperations.map((op) => {
                        const meta = operationActionLabel(op.action);
                        return (
                          <tr key={op.id}>
                            <td className="mono" style={{ whiteSpace: 'nowrap', color: 'var(--text-tertiary)', fontSize: 12 }}>
                              {formatDateTime(op.created_at)}
                            </td>
                            <td>
                              <span className={`pill ${meta.tone}`}>{meta.label}</span>
                            </td>
                            <td>{op.summary}</td>
                            <td className="mono" style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                              {op.target_mac || '—'}
                            </td>
                            <td style={{ fontSize: 12, color: 'var(--text-tertiary)' }}>{op.actor}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </div>
            </>
          )}
        </div>
      ) : (
        <>
          {/* Aligned 5-Column Device List (Desktop) / 2-Tier Stack (Mobile) */}
          {loading ? (
            <div className="surface-card" style={{ color: 'var(--text-secondary)' }}>
              Đang tải danh sách thiết bị...
            </div>
          ) : filteredDevices.length === 0 ? (
            <div className="surface-card stack" style={{ alignItems: 'center', padding: 32, textAlign: 'center', gap: 12 }}>
              <span style={{ color: 'var(--text-secondary)', fontSize: 14 }}>
                {mainTab === 'pending'
                  ? 'Hàng chờ trống — chưa phát hiện địa chỉ MAC mới'
                  : 'Không có thiết bị nào khớp bộ lọc hiện tại'}
              </span>
              {mainTab === 'pending' && (
                <button className="btn btn-sm" onClick={handleRescan} disabled={rescanning}>
                  <RefreshCw size={16} strokeWidth={1.5} /> Quét lại Router
                </button>
              )}
            </div>
          ) : (
            <div className="device-list-panel">
              <div className="device-list-header">
                <span>Thiết bị</span>
                <span>Kết nối</span>
                <span>Địa chỉ IP</span>
                <span>Thời gian</span>
                <span style={{ textAlign: 'right' }}>Thao tác</span>
              </div>

              {filteredDevices.map((d) => {
                const isManaged = mainTab === 'managed';
                const allowed = isManaged ? d.desired_allowed : d.router_whitelisted;
                const liveRem = allowed && d.access_expires_at ? computeLiveRemaining(d.access_expires_at, nowMs) : null;
                const isTimedActive = liveRem !== null && liveRem > 0;

                const dotClass = d.has_discrepancy
                  ? 'danger'
                  : isManaged && !allowed
                    ? 'danger'
                    : isManaged && isTimedActive
                      ? 'accent'
                      : d.online
                        ? isManaged
                          ? 'good'
                          : 'blue'
                        : '';

                const bandLabel = d.is_lan ? 'LAN' : d.wifi_band === '5G' ? '5 GHz' : d.wifi_band === '2.4G' ? '2.4 GHz' : 'Wi-Fi';

                return (
                  <div
                    key={d.mac}
                    className={`device-row-item ${d.has_discrepancy ? 'is-drift' : ''}`}
                    onClick={() => setHistoryDevice(d)}
                  >
                    {/* Column 1: Identity */}
                    <div className="device-identity">
                      <div className="device-icon-tile">
                        {renderSmartDeviceIcon(d, isManaged, allowed, isTimedActive)}
                        {dotClass && <span className={`sig-dot ${dotClass}`} />}
                      </div>
                      <div className="device-name-col">
                        <div className="device-name-line">
                          <span className="device-name">{d.display_name}</span>
                          {d.notes && <span className="device-note">· {d.notes}</span>}
                          {d.has_discrepancy && <span className="pill danger">Lệch</span>}
                          {d.sync_status === 'push_failed' && !d.has_discrepancy && (
                            <span className="pill warn" title={d.sync_error}>
                              Đang thử lại
                            </span>
                          )}
                        </div>
                        <div className="device-mac-sub">
                          <span>{d.mac}</span>
                          {d.is_randomized_mac && (
                            <span style={{ color: 'var(--warn)' }}>MAC ngẫu nhiên</span>
                          )}
                        </div>
                      </div>
                    </div>

                    {/* Column 2 (Desktop): Connection & Signal Gauge */}
                    <div className="col-cell">
                      {isManaged && !allowed ? (
                        <>
                          <span style={{ color: 'var(--danger)' }}>Đang chặn</span>
                          <span className="col-cell-sub">{formatRelativeTime(d.last_seen_at)}</span>
                        </>
                      ) : d.online ? (
                        <>
                          <div className="row" style={{ gap: 8 }}>
                            <span style={{ color: 'var(--text)' }}>{bandLabel}</span>
                            {!d.is_lan && <SignalBars signal={d.signal} />}
                          </div>
                          {isManaged && isTimedActive ? (
                            <span className="countdown-text" title={`Tự chặn lúc ${formatDateTime(d.access_expires_at)}`}>
                              Còn {formatCountdown(liveRem!)}
                            </span>
                          ) : (
                            <span className="col-cell-sub">Trực tuyến</span>
                          )}
                        </>
                      ) : (
                        <>
                          <span style={{ color: 'var(--text-tertiary)' }}>Ngoại tuyến</span>
                          {isManaged && isTimedActive ? (
                            <span className="countdown-text">Còn {formatCountdown(liveRem!)}</span>
                          ) : (
                            <span className="col-cell-sub">{formatRelativeTime(d.last_seen_at)}</span>
                          )}
                        </>
                      )}
                    </div>

                    {/* Column 3 (Desktop): IP Address */}
                    <div className="col-cell">
                      <span className="mono" style={{ color: d.online ? 'var(--text)' : 'var(--text-tertiary)' }}>
                        {d.ips[0] || '—'}
                      </span>
                      {d.origin_name && d.origin_name !== d.display_name && (
                        <span className="col-cell-sub" style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                          {d.origin_name}
                        </span>
                      )}
                    </div>

                    {/* Column 4 (Desktop): Session & Total 24/7 */}
                    <div className="col-cell">
                      <span className="mono" style={{ color: d.online ? 'var(--text)' : 'var(--text-tertiary)' }}>
                        {d.online && d.session_seconds > 0 ? formatDuration(d.session_seconds) : '—'}
                      </span>
                      <span className="col-cell-sub mono">
                        Tổng {formatDuration(d.total_online_seconds)}
                      </span>
                    </div>

                    {/* Mobile Compact Metadata Strip (cleanly aligned under device name) */}
                    <div className="mobile-meta-strip">
                      {isManaged && !allowed ? (
                        <span style={{ color: 'var(--danger)' }}>Đang chặn</span>
                      ) : d.online ? (
                        <>
                          <span style={{ color: 'var(--text)' }}>{bandLabel}</span>
                          {!d.is_lan && <SignalBars signal={d.signal} />}
                        </>
                      ) : (
                        <span style={{ color: 'var(--text-tertiary)' }}>{formatRelativeTime(d.last_seen_at)}</span>
                      )}
                      {isManaged && isTimedActive && (
                        <span className="countdown-text">Còn {formatCountdown(liveRem!)}</span>
                      )}
                      {d.ips[0] && <span className="mono">{d.ips[0]}</span>}
                      {d.online && d.session_seconds > 0 && (
                        <span className="mono">Phiên {formatDuration(d.session_seconds)}</span>
                      )}
                      {d.total_online_seconds > 0 && (
                        <span className="mono" style={{ color: 'var(--text-tertiary)' }}>
                          Tổng {formatDuration(d.total_online_seconds)}
                        </span>
                      )}
                    </div>

                    {/* Column 5: Actions */}
                    {mainTab === 'pending' ? (
                      <div className="device-actions pending-actions" onClick={(e) => e.stopPropagation()}>
                        <button
                          className="btn btn-sm btn-primary"
                          disabled={busyMac === d.mac}
                          onClick={() => openApproveModal(d)}
                        >
                          <CheckCircle2 size={16} strokeWidth={1.5} /> Thêm quản lý
                        </button>
                        <button
                          className="btn btn-icon btn-ghost"
                          disabled={busyMac === d.mac}
                          onClick={() => handleDeleteDevice(d)}
                          title="Xóa khỏi hàng chờ"
                          aria-label="Xóa khỏi hàng chờ"
                          style={{ color: 'var(--danger)' }}
                        >
                          <Trash2 size={16} strokeWidth={1.5} />
                        </button>
                      </div>
                    ) : (
                      <div className="device-actions" onClick={(e) => e.stopPropagation()}>
                        <button
                          className={`btn btn-sm ${isTimedActive ? 'btn-warn' : ''}`}
                          disabled={busyMac === d.mac}
                          onClick={() => openTimerModal(d, isTimedActive)}
                          title={isTimedActive ? 'Gia hạn hẹn giờ' : 'Hẹn giờ truy cập'}
                        >
                          <Timer size={16} strokeWidth={1.5} />
                          <span className="mobile-only">{isTimedActive ? 'Gia hạn' : 'Hẹn giờ'}</span>
                        </button>

                        {allowed ? (
                          <button
                            className="btn btn-sm btn-danger"
                            disabled={busyMac === d.mac}
                            onClick={() => handleQuickPolicy(d, 'blocked')}
                          >
                            <span>Chặn</span>
                          </button>
                        ) : (
                          <button
                            className="btn btn-sm btn-good"
                            disabled={busyMac === d.mac}
                            onClick={() => handleQuickPolicy(d, 'permanent')}
                          >
                            <span>Mở</span>
                          </button>
                        )}

                        <button
                          className="btn btn-icon mobile-only"
                          onClick={() => setHistoryDevice(d)}
                          title="Chi tiết thiết bị"
                          aria-label="Chi tiết thiết bị"
                        >
                          <MoreHorizontal size={16} strokeWidth={1.5} />
                        </button>

                        <button
                          className="btn btn-icon btn-ghost desktop-only"
                          onClick={() => {
                            setRenameTarget(d);
                            setRenameValue(d.display_name);
                            setRenameNotes(d.notes || '');
                          }}
                          title="Đổi tên và ghi chú"
                        >
                          <Edit3 size={16} strokeWidth={1.5} />
                        </button>

                        <button
                          className="btn btn-icon btn-ghost desktop-only"
                          onClick={() => setHistoryDevice(d)}
                          title="Lịch sử thiết bị"
                        >
                          <Clock size={16} strokeWidth={1.5} />
                        </button>

                        <button
                          className="btn btn-icon btn-ghost desktop-only"
                          disabled={busyMac === d.mac}
                          onClick={() => handleDeleteDevice(d)}
                          title="Xóa thiết bị"
                        >
                          <Trash2 size={16} strokeWidth={1.5} />
                        </button>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          )}

          {/* Restore deleted bar */}
          {snap && snap.deleted_count > 0 && (
            <div className="row" style={{ fontSize: 13, color: 'var(--text-tertiary)' }}>
              <span>Đang ẩn {snap.deleted_count} thiết bị đã xóa</span>
              <button
                className="btn btn-sm btn-ghost"
                onClick={async () => {
                  const r = await apiRequest<{ restored_count: number }>('/api/v1/devices/restore-deleted', {
                    method: 'POST',
                  });
                  onToast(`Đã khôi phục ${r.restored_count} thiết bị về hàng chờ`);
                  setMainTab('pending');
                  loadFromDb();
                }}
              >
                <RotateCcw size={16} strokeWidth={1.5} /> Khôi phục
              </button>
            </div>
          )}
        </>
      )}

      {/* Confirmation Dialog */}
      <ConfirmModal
        open={Boolean(confirmState)}
        title={confirmState?.title || ''}
        message={confirmState?.message || ''}
        confirmText={confirmState?.confirmText}
        destructive={confirmState?.destructive}
        busy={confirmBusy}
        onCancel={() => setConfirmState(null)}
        onConfirm={runConfirmed}
      />

      {/* History & Action Bottom Sheet / Drawer */}
      <DeviceHistoryDrawer
        device={historyDevice}
        onClose={() => setHistoryDevice(null)}
        onApprove={openApproveModal}
        onTimer={(d) => openTimerModal(d, Boolean(d.access_expires_at && d.desired_allowed))}
        onTogglePolicy={handleQuickPolicy}
        onRename={(d) => {
          setRenameTarget(d);
          setRenameValue(d.display_name);
          setRenameNotes(d.notes || '');
        }}
        onDelete={handleDeleteDevice}
      />

      {/* Pairing + Wi-Fi QR Code Modal */}
      <PairingQrModal
        open={pairingModalOpen}
        pairing={pairing}
        liveRemainingSeconds={livePairingSeconds}
        scanning={pairingScanning}
        busyMac={busyMac}
        onClose={() => setPairingModalOpen(false)}
        onScanNow={() => pollPairingOnce(true)}
        onStopPairing={handleStopPairing}
        onApproveCustom={(c) => {
          setPairingModalOpen(false);
          openApproveModal(candidateToDeviceItem(c));
        }}
        onQuickAllow2Hours={handleQuickAllow2Hours}
        onToast={onToast}
      />

      {/* Approve from Pending -> Managed Modal */}
      {approveTarget && (
        <div className="backdrop" onClick={() => setApproveTarget(null)}>
          <form className="modal stack" onClick={(e) => e.stopPropagation()} onSubmit={handleApproveSubmit}>
            <div>
              <h3 style={{ margin: 0 }}>Thêm thiết bị vào quản lý</h3>
              <div className="mono" style={{ fontSize: 12, color: 'var(--text-secondary)', marginTop: 4 }}>
                {approveTarget.mac} {approveTarget.ips[0] ? `• ${approveTarget.ips[0]}` : ''}
              </div>
            </div>

            <div>
              <label className="field-label">Tên quản lý</label>
              <input
                className="input"
                value={approveName}
                onChange={(e) => setApproveName(e.target.value)}
                placeholder="VD: iPad Bé Bi, TV Phòng Khách..."
                autoFocus
                required
              />
            </div>

            <div>
              <label className="field-label">Ghi chú (tùy chọn)</label>
              <input
                className="input"
                value={approveNotes}
                onChange={(e) => setApproveNotes(e.target.value)}
                placeholder="VD: Chỉ cho dùng buổi tối"
              />
            </div>

            <div>
              <label className="field-label">Quyền truy cập Wi-Fi (Whitelist)</label>
              <div className="filter-bar">
                <button
                  type="button"
                  className={`filter-tab ${approveMode === 'permanent' ? 'active' : ''}`}
                  onClick={() => setApproveMode('permanent')}
                >
                  Vĩnh viễn
                </button>
                <button
                  type="button"
                  className={`filter-tab ${approveMode === 'timed' ? 'active' : ''}`}
                  onClick={() => setApproveMode('timed')}
                >
                  Hẹn giờ
                </button>
                <button
                  type="button"
                  className={`filter-tab ${approveMode === 'blocked' ? 'active' : ''}`}
                  onClick={() => setApproveMode('blocked')}
                >
                  Chặn sẵn
                </button>
              </div>
            </div>

            {approveMode === 'timed' && (
              <div className="stack" style={{ gap: 8 }}>
                <div className="preset-grid">
                  {DURATION_PRESETS.map((p) => (
                    <button
                      type="button"
                      key={p.minutes}
                      className={`preset-btn ${approveMinutes === p.minutes ? 'active' : ''}`}
                      onClick={() => setApproveMinutes(p.minutes)}
                    >
                      {p.label}
                    </button>
                  ))}
                </div>
                <div>
                  <label className="field-label">Hoặc nhập số phút tùy chỉnh (tự chặn khi đếm về 0)</label>
                  <input
                    className="input"
                    type="number"
                    min={1}
                    max={10080}
                    value={approveMinutes}
                    onChange={(e) => setApproveMinutes(Math.max(1, Number(e.target.value) || 1))}
                  />
                </div>
              </div>
            )}

            <div className="row" style={{ justifyContent: 'flex-end', marginTop: 4 }}>
              <button className="btn" type="button" onClick={() => setApproveTarget(null)}>
                Hủy
              </button>
              <button className="btn btn-primary" type="submit" disabled={busyMac === approveTarget.mac}>
                Lưu vào quản lý
              </button>
            </div>
          </form>
        </div>
      )}

      {/* Timed Whitelist Countdown Modal */}
      {timerTarget && (
        <div className="backdrop" onClick={() => setTimerTarget(null)}>
          <form className="modal stack" onClick={(e) => e.stopPropagation()} onSubmit={handleTimerSubmit}>
            <div>
              <h3 style={{ margin: 0 }}>Cho phép Whitelist có thời hạn</h3>
              <div style={{ fontSize: 13, color: 'var(--text-secondary)', marginTop: 4 }}>
                {timerTarget.display_name} • <span className="mono">{timerTarget.mac}</span>
              </div>
            </div>

            {timerTarget.access_expires_at && timerTarget.desired_allowed && (
              <div className="filter-bar">
                <button
                  type="button"
                  className={`filter-tab ${timerExtend ? 'active' : ''}`}
                  onClick={() => setTimerExtend(true)}
                >
                  Cộng thêm thời gian
                </button>
                <button
                  type="button"
                  className={`filter-tab ${!timerExtend ? 'active' : ''}`}
                  onClick={() => setTimerExtend(false)}
                >
                  Đặt lại từ bây giờ
                </button>
              </div>
            )}

            <div className="preset-grid">
              {DURATION_PRESETS.map((p) => (
                <button
                  type="button"
                  key={p.minutes}
                  className={`preset-btn ${timerMinutes === p.minutes ? 'active' : ''}`}
                  onClick={() => setTimerMinutes(p.minutes)}
                >
                  {timerExtend ? `+${p.label}` : p.label}
                </button>
              ))}
            </div>

            <div>
              <label className="field-label">Số phút (Mac M1 Pro tự chặn 24/7 khi đếm về 0)</label>
              <input
                className="input"
                type="number"
                min={1}
                max={10080}
                value={timerMinutes}
                onChange={(e) => setTimerMinutes(Math.max(1, Number(e.target.value) || 1))}
              />
            </div>

            <div className="row-wrap" style={{ justifyContent: 'space-between', marginTop: 6 }}>
              <button
                type="button"
                className="btn btn-sm btn-good"
                onClick={async () => {
                  const target = timerTarget;
                  setTimerTarget(null);
                  const res = await apiRequest<{ message: string }>(
                    `/api/v1/devices/${encodeURIComponent(target.mac)}/access`,
                    { method: 'POST', body: JSON.stringify({ mode: 'permanent' }) },
                  );
                  onToast(res.message);
                  loadFromDb();
                }}
              >
                Chuyển Vĩnh viễn
              </button>

              <div className="row">
                <button className="btn" type="button" onClick={() => setTimerTarget(null)}>
                  Hủy
                </button>
                <button className="btn btn-primary" type="submit" disabled={busyMac === timerTarget.mac}>
                  {timerExtend ? `Cộng +${timerMinutes}p` : `Cho phép ${timerMinutes}p`}
                </button>
              </div>
            </div>
          </form>
        </div>
      )}

      {/* Rename & Notes Modal */}
      {renameTarget && (
        <div className="backdrop" onClick={() => setRenameTarget(null)}>
          <form className="modal stack" onClick={(e) => e.stopPropagation()} onSubmit={handleRenameSubmit}>
            <h3 style={{ margin: 0 }}>Đổi tên thiết bị quản lý</h3>
            <div className="mono" style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
              {renameTarget.mac}
            </div>
            <div>
              <label className="field-label">Tên thiết bị</label>
              <input
                className="input"
                value={renameValue}
                onChange={(e) => setRenameValue(e.target.value)}
                placeholder="Tên mới..."
                autoFocus
                required
              />
            </div>
            <div>
              <label className="field-label">Ghi chú quản lý (tùy chọn)</label>
              <input
                className="input"
                value={renameNotes}
                onChange={(e) => setRenameNotes(e.target.value)}
                placeholder="VD: Máy của bé, Phòng ngủ..."
              />
            </div>
            <div className="row" style={{ justifyContent: 'flex-end' }}>
              <button className="btn" type="button" onClick={() => setRenameTarget(null)}>
                Hủy
              </button>
              <button className="btn btn-primary" type="submit">
                Lưu thay đổi
              </button>
            </div>
          </form>
        </div>
      )}

      {/* Add Manual MAC Modal */}
      {manualOpen && (
        <div className="backdrop" onClick={() => setManualOpen(false)}>
          <form className="modal stack" onClick={(e) => e.stopPropagation()} onSubmit={handleAddManual}>
            <h3 style={{ margin: 0 }}>Thêm MAC vào danh sách quản lý</h3>
            <div>
              <label className="field-label">Địa chỉ MAC</label>
              <input
                className="input mono"
                value={manualMac}
                onChange={(e) => setManualMac(e.target.value)}
                placeholder="AA:BB:CC:11:22:33"
                required
              />
            </div>
            <div>
              <label className="field-label">Tên thiết bị</label>
              <input
                className="input"
                value={manualName}
                onChange={(e) => setManualName(e.target.value)}
                placeholder="VD: iPhone 16 Pro"
              />
            </div>
            <div>
              <label className="field-label">Ghi chú (tùy chọn)</label>
              <input
                className="input"
                value={manualNotes}
                onChange={(e) => setManualNotes(e.target.value)}
                placeholder="VD: Máy khách đến chơi"
              />
            </div>
            <div>
              <label className="field-label">Quyền truy cập ban đầu</label>
              <div className="filter-bar">
                <button
                  type="button"
                  className={`filter-tab ${manualMode === 'permanent' ? 'active' : ''}`}
                  onClick={() => setManualMode('permanent')}
                >
                  Vĩnh viễn
                </button>
                <button
                  type="button"
                  className={`filter-tab ${manualMode === 'timed' ? 'active' : ''}`}
                  onClick={() => setManualMode('timed')}
                >
                  Hẹn giờ
                </button>
                <button
                  type="button"
                  className={`filter-tab ${manualMode === 'blocked' ? 'active' : ''}`}
                  onClick={() => setManualMode('blocked')}
                >
                  Chặn sẵn
                </button>
              </div>
            </div>
            {manualMode === 'timed' && (
              <div className="preset-grid">
                {DURATION_PRESETS.map((p) => (
                  <button
                    type="button"
                    key={p.minutes}
                    className={`preset-btn ${manualMinutes === p.minutes ? 'active' : ''}`}
                    onClick={() => setManualMinutes(p.minutes)}
                  >
                    {p.label}
                  </button>
                ))}
              </div>
            )}
            <div className="row" style={{ justifyContent: 'flex-end' }}>
              <button className="btn" type="button" onClick={() => setManualOpen(false)}>
                Hủy
              </button>
              <button className="btn btn-primary" type="submit">
                Thêm vào quản lý
              </button>
            </div>
          </form>
        </div>
      )}
    </div>
  );
};
