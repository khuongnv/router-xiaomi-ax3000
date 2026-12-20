import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  AlertTriangle,
  ArrowDownToLine,
  ArrowUpFromLine,
  CheckCircle2,
  Clock,
  Database,
  Edit3,
  History,
  Hourglass,
  Inbox,
  MoreHorizontal,
  Plus,
  QrCode,
  Radar,
  RefreshCw,
  RotateCcw,
  Search,
  ShieldAlert,
  ShieldCheck,
  ShieldOff,
  Sparkles,
  Timer,
  Trash2,
  Wifi,
  WifiOff,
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
    const online = managedDevices.filter((d) => d.online).length;
    const timed = managedDevices.filter((d) => Boolean(d.access_expires_at) && d.desired_allowed).length;
    const blocked = managedDevices.filter((d) => !d.desired_allowed).length;
    return { all: managedDevices.length, online, timed, blocked };
  }, [managedDevices]);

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
        onToast(`Rescan xong: phát hiện ${res.new_pending_count} MAC mới trong Hàng chờ!`);
        setMainTab('pending');
      } else if (res.discrepancy_count > 0) {
        onToast(`Rescan xong: phát hiện ${res.discrepancy_count} sai lệch giữa DB và Router.`);
      } else {
        onToast(`Đã quét Router & đối soát DB khớp 100% (${res.snapshot.devices.length} thiết bị).`);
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
    <div className="stack">
      {/* Header */}
      <div className="page-header">
        <div className="row" style={{ width: '100%', justifyContent: 'space-between' }}>
          <div>
            <h2 className="page-title">Thiết bị Wi-Fi</h2>
            <div className="row-wrap" style={{ gap: 6, marginTop: 4 }}>
              <span className="pill blue desktop-only">
                <Database size={12} /> SQLite DB-First
              </span>
              {syncingBg ? (
                <span className="pill warn">
                  <RefreshCw size={11} className="spin" /> Đối soát Router...
                </span>
              ) : snap?.diagnostics.router_reachable === false ? (
                <span
                  className="pill warn"
                  title={snap.diagnostics.last_sync_error || 'Router tạm mất kết nối — đang hiển thị dữ liệu SQLite'}
                >
                  <WifiOff size={11} /> Router tạm bận • Dùng DB
                </span>
              ) : discrepancies.length > 0 ? (
                <span className="pill danger">
                  <AlertTriangle size={11} /> {discrepancies.length} lệch Router
                </span>
              ) : (
                <span className="pill good">
                  <CheckCircle2 size={11} /> Khớp Router • {formatRelativeTime(snap?.synced_at)}
                </span>
              )}
              <span className={`pill desktop-only ${isWhitelist ? 'good' : 'warn'}`}>
                {isWhitelist ? 'Whitelist' : 'Blacklist'}
              </span>
            </div>
          </div>
        </div>

        <div className="quick-actions">
          <button className="btn btn-primary" onClick={handleStartPairing}>
            {pairing?.active ? <QrCode size={15} /> : <Sparkles size={15} />}
            {pairing?.active ? `QR (${formatCountdown(livePairingSeconds)})` : 'Ghép nối + QR'}
          </button>

          <button className="btn" onClick={handleRescan} disabled={rescanning}>
            <Radar size={15} className={rescanning ? 'spin' : ''} />
            {rescanning ? 'Đang quét...' : 'Rescan'}
          </button>

          <div className="menu-wrap">
            <button
              className="btn btn-icon"
              onClick={() => setMoreMenuOpen((v) => !v)}
              aria-label="Thêm tùy chọn"
              title="Thêm tùy chọn"
            >
              <MoreHorizontal size={17} />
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
                    <Plus size={15} color="var(--accent)" /> Thêm MAC thủ công
                  </button>
                  <button
                    className="menu-item"
                    onClick={() => {
                      setMoreMenuOpen(false);
                      handleSwitchMode();
                    }}
                  >
                    {isWhitelist ? (
                      <ShieldCheck size={15} color="var(--good)" />
                    ) : (
                      <ShieldAlert size={15} color="var(--warn)" />
                    )}
                    {isWhitelist ? 'Đang bật Whitelist' : 'Chuyển sang Whitelist'}
                  </button>
                  {snap && snap.deleted_count > 0 && (
                    <button
                      className="menu-item"
                      onClick={async () => {
                        setMoreMenuOpen(false);
                        const r = await apiRequest<{ restored_count: number }>('/api/v1/devices/restore-deleted', {
                          method: 'POST',
                        });
                        onToast(`Đã khôi phục ${r.restored_count} thiết bị về Hàng chờ.`);
                        setMainTab('pending');
                        loadFromDb();
                      }}
                    >
                      <RotateCcw size={15} color="var(--blue)" /> Khôi phục đã xóa ({snap.deleted_count})
                    </button>
                  )}
                </div>
              </>
            )}
          </div>
        </div>
      </div>

      {/* Discrepancy / Drift Alert Banner (ONLY appears when DB != Router) */}
      {discrepancies.length > 0 && (
        <div
          className="glass-card stack"
          style={{
            borderColor: 'rgba(255, 69, 58, 0.5)',
            background: 'linear-gradient(135deg, rgba(255, 69, 58, 0.12), rgba(28, 28, 30, 0.85))',
          }}
        >
          <div className="row-wrap">
            <AlertTriangle size={18} color="var(--danger)" />
            <div style={{ flex: 1 }}>
              <strong style={{ fontSize: 14.5 }}>
                Phát hiện {discrepancies.length} sai lệch giữa SQLite DB và Router Xiaomi AX3000
              </strong>
              <div style={{ fontSize: 12.5, color: 'var(--text-secondary)', marginTop: 2 }}>
                Chọn đồng bộ để đưa cấu hình về một trạng thái thống nhất (DB là nguồn quản lý chính).
              </div>
            </div>
            <div className="row-wrap">
              <button
                className="btn btn-sm btn-primary"
                disabled={reconciling}
                onClick={() => handleReconcile('push_db_to_router')}
              >
                <ArrowUpFromLine size={14} /> Đẩy DB → Router
              </button>
              <button
                className="btn btn-sm"
                disabled={reconciling}
                onClick={() => handleReconcile('pull_router_to_db')}
              >
                <ArrowDownToLine size={14} /> Cập nhật DB ← Router
              </button>
            </div>
          </div>

          <div className="stack" style={{ gap: 6 }}>
            {discrepancies.map((item) => (
              <div
                key={item.id}
                className="row-wrap"
                style={{
                  padding: '8px 12px',
                  borderRadius: 12,
                  background: 'rgba(0, 0, 0, 0.35)',
                  border: '0.75px solid rgba(255,255,255,0.08)',
                  fontSize: 12.5,
                }}
              >
                <div style={{ flex: 1, minWidth: 200 }}>
                  <div>{item.message}</div>
                  <div style={{ fontSize: 11.5, color: 'var(--text-secondary)', marginTop: 2 }}>
                    DB: <strong>{item.db_state}</strong> • Router: <strong>{item.router_state}</strong>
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
        <div className="glass-card stack" style={{ borderColor: 'rgba(255, 159, 10, 0.5)' }}>
          <div className="row-wrap">
            <span className="countdown-pill">
              <Sparkles size={13} /> Đang mở ghép nối: còn {formatCountdown(livePairingSeconds)}
            </span>
            <span style={{ fontSize: 13, color: 'var(--text-secondary)' }}>
              Mở mã QR Wi-Fi cho máy mới quét, sau đó duyệt 1 chạm ngay khi máy kết nối.
            </span>
            <div className="spacer" />
            <button className="btn btn-sm btn-primary" onClick={() => setPairingModalOpen(true)}>
              <QrCode size={14} /> Mở QR & Quét ({(pairing.candidates || []).length})
            </button>
            <button className="btn btn-sm btn-danger" onClick={handleStopPairing}>
              Khóa Whitelist ngay
            </button>
          </div>
          {(pairing.candidates || []).length > 0 && (
            <div className="stack" style={{ gap: 8 }}>
              {pairing.candidates!.map((c) => (
                <div
                  key={c.mac}
                  className="row-wrap"
                  style={{ padding: '10px 12px', borderRadius: 14, background: 'rgba(255,255,255,0.04)' }}
                >
                  <div>
                    <strong>{c.display_name}</strong>
                    <div className="mono" style={{ fontSize: 11.5, color: 'var(--text-secondary)' }}>
                      {c.mac} {c.ips[0] ? `• ${c.ips[0]}` : ''}
                    </div>
                  </div>
                  <div className="spacer" />
                  <button
                    className="btn btn-sm"
                    disabled={busyMac === c.mac}
                    onClick={() => handleQuickAllow2Hours(c)}
                    style={{ borderColor: 'rgba(255, 159, 10, 0.5)', color: '#ffd166' }}
                  >
                    <Timer size={13} /> Cho phép 2g
                  </button>
                  <button
                    className="btn btn-sm btn-good"
                    onClick={() => openApproveModal(candidateToDeviceItem(c))}
                  >
                    <CheckCircle2 size={14} /> Thêm vào quản lý
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      )}

      {/* Primary Tabs: Quản lý | Hàng chờ | Nhật ký */}
      <div className="stack" style={{ gap: 10 }}>
        <div className="filter-bar">
          <button
            className={`filter-tab ${mainTab === 'managed' ? 'active' : ''}`}
            onClick={() => setMainTab('managed')}
            style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 5 }}
          >
            <ShieldCheck size={14} className="desktop-only" />
            <span>Quản lý</span>
            <span className="badge-count">{managedDevices.length}</span>
          </button>

          <button
            className={`filter-tab ${mainTab === 'pending' ? 'active' : ''}`}
            onClick={() => setMainTab('pending')}
            style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 5 }}
          >
            <Inbox size={14} className="desktop-only" />
            <span>Hàng chờ</span>
            <span className={`badge-count ${pendingDevices.length > 0 ? 'alert' : ''}`}>
              {pendingDevices.length}
            </span>
          </button>

          <button
            className={`filter-tab ${mainTab === 'operations' ? 'active' : ''}`}
            onClick={() => setMainTab('operations')}
            style={{ display: 'flex', alignItems: 'center', justifyContent: 'center', gap: 5 }}
          >
            <History size={14} className="desktop-only" />
            <span>Nhật ký</span>
          </button>
        </div>

        <div style={{ position: 'relative' }}>
          <Search size={15} style={{ position: 'absolute', left: 12, top: 12, color: 'var(--text-secondary)' }} />
          <input
            className="input"
            style={{ paddingLeft: 36 }}
            placeholder={mainTab === 'operations' ? 'Tìm trong nhật ký...' : 'Tìm tên, ghi chú, IP, MAC...'}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
          />
        </div>
      </div>

      {/* Tab 3: Dedicated Operation Logs (Cards on Mobile, Table on Desktop) */}
      {mainTab === 'operations' ? (
        <div className="stack" style={{ gap: 10 }}>
          <div className="row">
            <span style={{ fontSize: 13, fontWeight: 600, color: 'var(--text-secondary)' }}>
              Nhật ký thao tác ({filteredOperations.length})
            </span>
            <div className="spacer" />
            <button className="btn btn-sm" onClick={loadOperations} disabled={opsLoading}>
              <RefreshCw size={13} className={opsLoading ? 'spin' : ''} /> Làm mới
            </button>
          </div>

          {opsLoading ? (
            <div className="glass-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
              Đang tải nhật ký...
            </div>
          ) : filteredOperations.length === 0 ? (
            <div className="glass-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
              Chưa có bản ghi thao tác nào.
            </div>
          ) : (
            <>
              {/* Mobile Card List */}
              <div className="mobile-only stack" style={{ gap: 8, width: '100%' }}>
                {filteredOperations.map((op) => {
                  const meta = operationActionLabel(op.action);
                  return (
                    <div
                      key={op.id}
                      className="glass-card"
                      style={{ padding: '11px 13px', display: 'flex', flexDirection: 'column', gap: 6 }}
                    >
                      <div className="row">
                        <span className={`pill ${meta.tone}`}>{meta.label}</span>
                        <div className="spacer" />
                        <span style={{ fontSize: 11.5, color: 'var(--text-secondary)' }}>
                          {formatRelativeTime(op.created_at)}
                        </span>
                      </div>
                      <div style={{ fontSize: 13.5, lineHeight: 1.4 }}>{op.summary}</div>
                      <div className="row" style={{ fontSize: 11.5, color: 'var(--text-tertiary)' }}>
                        <span className="mono">{op.target_mac || 'ROUTER'}</span>
                        <div className="spacer" />
                        <span>{op.actor}</span>
                      </div>
                    </div>
                  );
                })}
              </div>

              {/* Desktop Table */}
              <div className="glass-card desktop-only" style={{ width: '100%', padding: 14 }}>
                <div className="table-wrap" style={{ width: '100%' }}>
                  <table>
                    <thead>
                      <tr>
                        <th>Thời gian</th>
                        <th>Thao tác</th>
                        <th>Nội dung</th>
                        <th>MAC</th>
                        <th>Thực hiện</th>
                      </tr>
                    </thead>
                    <tbody>
                      {filteredOperations.map((op) => {
                        const meta = operationActionLabel(op.action);
                        return (
                          <tr key={op.id}>
                            <td style={{ whiteSpace: 'nowrap', color: 'var(--text-secondary)', fontSize: 12 }}>
                              {formatDateTime(op.created_at)}
                            </td>
                            <td>
                              <span className={`pill ${meta.tone}`}>{meta.label}</span>
                            </td>
                            <td>{op.summary}</td>
                            <td className="mono" style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
                              {op.target_mac || '—'}
                            </td>
                            <td style={{ fontSize: 12, color: 'var(--text-secondary)' }}>{op.actor}</td>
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
          {/* Sub-filter pills for Managed / Info for Pending */}
          {mainTab === 'managed' ? (
            <div className="sub-pills">
              <button className={`sub-pill ${subFilter === 'all' ? 'active' : ''}`} onClick={() => setSubFilter('all')}>
                Tất cả ({managedStats.all})
              </button>
              <button
                className={`sub-pill ${subFilter === 'online' ? 'active' : ''}`}
                onClick={() => setSubFilter('online')}
              >
                Đang online ({managedStats.online})
              </button>
              <button
                className={`sub-pill ${subFilter === 'timed' ? 'active' : ''}`}
                onClick={() => setSubFilter('timed')}
              >
                Đang hẹn giờ ({managedStats.timed})
              </button>
              <button
                className={`sub-pill ${subFilter === 'blocked' ? 'active' : ''}`}
                onClick={() => setSubFilter('blocked')}
              >
                Đang chặn ({managedStats.blocked})
              </button>
            </div>
          ) : (
            <div
              className="desktop-only glass-card row-wrap"
              style={{
                padding: '11px 14px',
                background: 'rgba(255, 105, 0, 0.06)',
                borderColor: 'rgba(255, 105, 0, 0.25)',
                width: '100%',
              }}
            >
              <Inbox size={15} color="var(--accent)" />
              <span style={{ fontSize: 12.5, color: 'var(--text-secondary)', flex: 1 }}>
                MAC mới từ Router tự vào Hàng chờ. Bấm <strong>+ Quản lý</strong> hoặc <strong>Xóa</strong> (chạm vào
                thẻ để xem chi tiết).
              </span>
            </div>
          )}

          {/* Device List */}
          <div className="stack" style={{ gap: 10 }}>
            {loading ? (
              <div className="glass-card" style={{ color: 'var(--text-secondary)' }}>
                Đang đọc danh sách thiết bị từ SQLite...
              </div>
            ) : filteredDevices.length === 0 ? (
              <div className="glass-card stack" style={{ alignItems: 'center', padding: 32, textAlign: 'center' }}>
                <span style={{ color: 'var(--text-secondary)', fontSize: 14 }}>
                  {mainTab === 'pending'
                    ? 'Hàng chờ đang trống — không có địa chỉ MAC mới nào chờ duyệt.'
                    : 'Không có thiết bị nào khớp bộ lọc hiện tại.'}
                </span>
                {mainTab === 'pending' && (
                  <button className="btn btn-sm" onClick={handleRescan} disabled={rescanning}>
                    <Radar size={14} /> Quét lại Router (Rescan)
                  </button>
                )}
              </div>
            ) : (
              filteredDevices.map((d) => {
                const allowed = mainTab === 'managed' ? d.desired_allowed : d.router_whitelisted;
                const liveRem = allowed && d.access_expires_at ? computeLiveRemaining(d.access_expires_at, nowMs) : null;
                const isTimedActive = liveRem !== null && liveRem > 0;

                const statusClass =
                  mainTab === 'pending'
                    ? d.online
                      ? 'pending-online'
                      : ''
                    : !allowed
                      ? 'blocked'
                      : isTimedActive
                        ? 'timed'
                        : d.online
                          ? 'online'
                          : '';

                const statusTitle =
                  mainTab === 'pending'
                    ? d.online
                      ? 'Hàng chờ (Đang online)'
                      : 'Hàng chờ (Offline)'
                    : !allowed
                      ? 'Đang chặn Wi-Fi'
                      : isTimedActive
                        ? `Đang hẹn giờ • Tự chặn lúc ${formatDateTime(d.access_expires_at)}`
                        : d.online
                          ? 'Đang online (Cho phép)'
                          : 'Offline (Cho phép)';

                const bandTag = d.is_lan
                  ? 'LAN'
                  : d.wifi_band
                    ? `${d.wifi_band}${d.signal != null ? ` ${d.signal}%` : ''}`
                    : 'Wi-Fi';
                const metaLine = d.online
                  ? `${bandTag} • ${d.ips[0] || d.mac} • ${formatDuration(d.session_seconds)}`
                  : `${formatRelativeTime(d.last_seen_at)} • ${d.notes || d.ips[0] || d.mac}`;

                return (
                  <div
                    key={d.mac}
                    className="device-row"
                    onClick={() => setHistoryDevice(d)}
                    style={{
                      borderColor: d.has_discrepancy
                        ? 'rgba(255, 69, 58, 0.55)'
                        : isTimedActive
                          ? 'rgba(255, 159, 10, 0.42)'
                          : mainTab === 'managed' && !allowed
                            ? 'rgba(255, 69, 58, 0.35)'
                            : undefined,
                    }}
                  >
                    <div className="device-main">
                      {/* Unified Status Icon: Blocked / Timed / Online / Offline / Drift */}
                      <div
                        className={`device-status-icon ${statusClass} ${d.has_discrepancy ? 'drift' : ''}`}
                        title={d.has_discrepancy ? d.discrepancy_message || statusTitle : statusTitle}
                      >
                        {d.has_discrepancy ? (
                          <AlertTriangle size={16} color="var(--danger)" />
                        ) : mainTab === 'managed' && !allowed ? (
                          <ShieldOff size={16} />
                        ) : mainTab === 'managed' && isTimedActive ? (
                          <Hourglass size={16} />
                        ) : d.online ? (
                          <Wifi size={16} />
                        ) : (
                          <WifiOff size={15} />
                        )}
                      </div>

                      <div className="device-info">
                        {/* Full unobstructed width for Device Name (up to 2 lines) */}
                        <div className="device-name">{d.display_name}</div>

                        {/* Secondary line: Countdown + concise status/IP/last-seen */}
                        <div className="device-sub">
                          {mainTab === 'managed' && isTimedActive && (
                            <span className="countdown-pill" style={{ padding: '1px 7px', fontSize: 11 }}>
                              {formatCountdown(liveRem!)}
                            </span>
                          )}
                          {d.has_discrepancy && (
                            <span style={{ color: 'var(--danger)', fontWeight: 600 }}>Lệch Router •</span>
                          )}
                          <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            {metaLine}
                          </span>
                        </div>

                        <div
                          className="row-wrap desktop-only"
                          style={{ gap: 10, marginTop: 4, fontSize: 11.5, color: 'var(--text-tertiary)' }}
                        >
                          <span className="mono">{d.mac}</span>
                          {d.notes && <span>{d.notes}</span>}
                          {d.is_randomized_mac && <span style={{ color: 'var(--warn)' }}>MAC ngẫu nhiên</span>}
                          <span>Tổng 24/7: {formatDuration(d.total_online_seconds)}</span>
                        </div>
                      </div>
                    </div>

                    {/* Action buttons (Clean 2 buttons on Mobile, full quick bar on Desktop) */}
                    {mainTab === 'pending' ? (
                      <div className="device-actions" onClick={(e) => e.stopPropagation()}>
                        <button
                          className="btn btn-sm btn-primary"
                          disabled={busyMac === d.mac}
                          onClick={() => openApproveModal(d)}
                        >
                          <CheckCircle2 size={14} /> Quản lý
                        </button>
                        <button
                          className="btn btn-icon btn-danger"
                          disabled={busyMac === d.mac}
                          onClick={() => handleDeleteDevice(d)}
                          title="Xóa khỏi hàng chờ"
                        >
                          <Trash2 size={14} />
                        </button>
                      </div>
                    ) : (
                      <div className="device-actions" onClick={(e) => e.stopPropagation()}>
                        <button
                          className="btn btn-icon"
                          disabled={busyMac === d.mac}
                          onClick={() => openTimerModal(d, isTimedActive)}
                          title={isTimedActive ? 'Gia hạn hẹn giờ' : 'Cho phép hẹn giờ (2 tiếng)'}
                          style={
                            isTimedActive
                              ? { borderColor: 'rgba(255, 159, 10, 0.55)', color: '#ffd166' }
                              : undefined
                          }
                        >
                          <Timer size={15} />
                        </button>

                        {allowed ? (
                          <button
                            className="btn btn-sm btn-danger"
                            disabled={busyMac === d.mac}
                            onClick={() => handleQuickPolicy(d, 'blocked')}
                          >
                            Chặn
                          </button>
                        ) : (
                          <button
                            className="btn btn-sm btn-good"
                            disabled={busyMac === d.mac}
                            onClick={() => handleQuickPolicy(d, 'permanent')}
                          >
                            Mở
                          </button>
                        )}

                        <button
                          className="btn btn-icon desktop-only"
                          onClick={() => {
                            setRenameTarget(d);
                            setRenameValue(d.display_name);
                            setRenameNotes(d.notes || '');
                          }}
                          title="Đổi tên & ghi chú"
                        >
                          <Edit3 size={14} />
                        </button>

                        <button
                          className="btn btn-icon desktop-only"
                          onClick={() => setHistoryDevice(d)}
                          title="Lịch sử thiết bị"
                        >
                          <Clock size={14} />
                        </button>

                        <button
                          className="btn btn-icon desktop-only"
                          disabled={busyMac === d.mac}
                          onClick={() => handleDeleteDevice(d)}
                          title="Xóa thiết bị"
                          style={{ color: 'var(--danger)' }}
                        >
                          <Trash2 size={14} />
                        </button>
                      </div>
                    )}
                  </div>
                );
              })
            )}
          </div>

          {/* Restore deleted bar */}
          {snap && snap.deleted_count > 0 && (
            <div className="row" style={{ fontSize: 12.5, color: 'var(--text-secondary)', marginTop: 4 }}>
              <span>Đang ẩn {snap.deleted_count} thiết bị đã xóa.</span>
              <button
                className="btn btn-sm"
                onClick={async () => {
                  const r = await apiRequest<{ restored_count: number }>('/api/v1/devices/restore-deleted', {
                    method: 'POST',
                  });
                  onToast(`Đã khôi phục ${r.restored_count} thiết bị về Hàng chờ.`);
                  setMainTab('pending');
                  loadFromDb();
                }}
              >
                <RotateCcw size={13} /> Khôi phục về Hàng chờ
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
