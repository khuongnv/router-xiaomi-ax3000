import React, { useCallback, useEffect, useState } from 'react';
import { KeyRound, Power, RefreshCw, Terminal } from 'lucide-react';
import { apiRequest } from '../api/client';
import { ConfirmModal } from '../components/ConfirmModal';
import type { PollerStatus } from '../types';
import { formatRelativeTime } from '../utils/formatters';

interface SystemPageProps {
  onToast: (msg: string) => void;
}

interface SystemPayload {
  router_host: string;
  newstatus: { hardware?: Record<string, string> };
  wan_info: { info?: Record<string, unknown> };
  lan_info: { info?: Record<string, unknown> };
  router_name: { name?: string };
  poller: PollerStatus;
}

export const SystemPage: React.FC<SystemPageProps> = ({ onToast }) => {
  const [sys, setSys] = useState<SystemPayload | null>(null);
  const [loading, setLoading] = useState(true);
  const [routerName, setRouterName] = useState('');

  // Change Backend account password
  const [curPwd, setCurPwd] = useState('');
  const [newPwd, setNewPwd] = useState('');
  const [pwdBusy, setPwdBusy] = useState(false);

  // API Console
  const [method, setMethod] = useState<'GET' | 'POST'>('GET');
  const [endpoint, setEndpoint] = useState('misystem/newstatus');
  const [params, setParams] = useState('');
  const [consoleOut, setConsoleOut] = useState<string>('');

  const [confirmReboot, setConfirmReboot] = useState(false);
  const [rebootBusy, setRebootBusy] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiRequest<SystemPayload>('/api/v1/system');
      setSys(res);
      setRouterName(res.router_name?.name || '');
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không tải được thông tin hệ thống.');
    } finally {
      setLoading(false);
    }
  }, [onToast]);

  useEffect(() => {
    load();
  }, [load]);

  const handleRenameRouter = async (e: React.FormEvent) => {
    e.preventDefault();
    try {
      await apiRequest('/api/v1/system/rename', {
        method: 'POST',
        body: JSON.stringify({ name: routerName.trim() }),
      });
      onToast('Đã đổi tên router.');
      load();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Đổi tên router thất bại.');
    }
  };

  const handleChangePwd = async (e: React.FormEvent) => {
    e.preventDefault();
    setPwdBusy(true);
    try {
      const res = await apiRequest<{ message: string }>('/api/v1/auth/change-password', {
        method: 'POST',
        body: JSON.stringify({ current_password: curPwd, new_password: newPwd }),
      });
      onToast(res.message);
      setCurPwd('');
      setNewPwd('');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Đổi mật khẩu thất bại.');
    } finally {
      setPwdBusy(false);
    }
  };

  const handleProxyRun = async (e: React.FormEvent) => {
    e.preventDefault();
    const cleanEp = endpoint.trim().replace(/^\/+/, '');
    const url =
      method === 'GET' && params.trim()
        ? `/api/v1/system/proxy/${cleanEp}?${params.trim()}`
        : `/api/v1/system/proxy/${cleanEp}`;
    try {
      const res = await apiRequest<unknown>(url, {
        method,
        headers: method === 'POST' ? { 'Content-Type': 'application/x-www-form-urlencoded' } : undefined,
        body: method === 'POST' ? params.trim() : undefined,
      });
      setConsoleOut(JSON.stringify(res, null, 2));
    } catch (err) {
      setConsoleOut(err instanceof Error ? err.message : 'Lỗi gọi endpoint.');
    }
  };

  const handleReboot = async () => {
    setRebootBusy(true);
    try {
      await apiRequest('/api/v1/system/reboot', { method: 'POST' });
      onToast('Đã gửi lệnh khởi động lại Router AX3000.');
      setConfirmReboot(false);
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không khởi động lại được router.');
    } finally {
      setRebootBusy(false);
    }
  };

  const hw = sys?.newstatus?.hardware || {};

  return (
    <div className="stack">
      <div className="page-header">
        <div>
          <h2 className="page-title">Hệ thống & Bảo mật</h2>
          <p className="page-sub">Thông tin Router AX3000, dịch vụ Mac M1 Pro 24/7 và API Console</p>
        </div>
        <button className="btn btn-sm" onClick={load} disabled={loading}>
          <RefreshCw size={14} /> Làm mới
        </button>
      </div>

      <div className="grid-2">
        <div className="glass-card stack">
          <h3 style={{ margin: 0, fontSize: 16 }}>Phần cứng & Dịch vụ 24/7</h3>
          <div className="stack" style={{ gap: 8, fontSize: 13 }}>
            <div className="row">
              <span style={{ color: 'var(--text-secondary)' }}>Router LAN</span>
              <div className="spacer" />
              <span className="mono">{sys?.router_host || '—'}</span>
            </div>
            <div className="row">
              <span style={{ color: 'var(--text-secondary)' }}>Model / Firmware</span>
              <div className="spacer" />
              <span>
                {hw.platform || 'RA80'} • {hw.version || '—'}
              </span>
            </div>
            <div className="row">
              <span style={{ color: 'var(--text-secondary)' }}>MAC Router</span>
              <div className="spacer" />
              <span className="mono">{hw.mac || '—'}</span>
            </div>
            <div className="row">
              <span style={{ color: 'var(--text-secondary)' }}>Poller 24/7 (SQLite)</span>
              <div className="spacer" />
              <span>
                {sys?.poller?.running ? `Đang chạy (${sys.poller.poll_count} lượt • ${formatRelativeTime(sys.poller.last_poll_at)})` : 'Tạm dừng'}
              </span>
            </div>
          </div>

          <form className="row" onSubmit={handleRenameRouter} style={{ marginTop: 6 }}>
            <input
              className="input"
              value={routerName}
              onChange={(e) => setRouterName(e.target.value)}
              placeholder="Tên Router"
            />
            <button className="btn btn-primary" type="submit">
              Đổi tên
            </button>
          </form>

          <button className="btn btn-danger" onClick={() => setConfirmReboot(true)}>
            <Power size={15} /> Khởi động lại Router
          </button>
        </div>

        <form className="glass-card stack" onSubmit={handleChangePwd}>
          <div className="row" style={{ gap: 8 }}>
            <KeyRound size={17} color="var(--accent)" />
            <h3 style={{ margin: 0, fontSize: 16 }}>Đổi mật khẩu tài khoản quản trị</h3>
          </div>
          <div>
            <label className="field-label">Mật khẩu hiện tại</label>
            <input
              className="input"
              type="password"
              value={curPwd}
              onChange={(e) => setCurPwd(e.target.value)}
              required
            />
          </div>
          <div>
            <label className="field-label">Mật khẩu mới (tối thiểu 6 ký tự)</label>
            <input
              className="input"
              type="password"
              value={newPwd}
              onChange={(e) => setNewPwd(e.target.value)}
              minLength={6}
              required
            />
          </div>
          <button className="btn btn-primary" type="submit" disabled={pwdBusy}>
            {pwdBusy ? 'Đang cập nhật...' : 'Cập nhật mật khẩu JWT'}
          </button>
        </form>
      </div>

      <form className="glass-card stack" onSubmit={handleProxyRun}>
        <div className="row" style={{ gap: 8 }}>
          <Terminal size={17} color="var(--blue)" />
          <h3 style={{ margin: 0, fontSize: 16 }}>LuCI API Console</h3>
        </div>
        <div className="row-wrap">
          <select
            className="select"
            style={{ width: 110 }}
            value={method}
            onChange={(e) => setMethod(e.target.value as 'GET' | 'POST')}
          >
            <option value="GET">GET</option>
            <option value="POST">POST</option>
          </select>
          <input
            className="input mono"
            style={{ flex: 1, minWidth: 200 }}
            value={endpoint}
            onChange={(e) => setEndpoint(e.target.value)}
            placeholder="misystem/devicelist"
          />
          <input
            className="input mono"
            style={{ flex: 1, minWidth: 180 }}
            value={params}
            onChange={(e) => setParams(e.target.value)}
            placeholder="key=val&key2=val2"
          />
          <button className="btn btn-primary" type="submit">
            Gửi lệnh
          </button>
        </div>
        {consoleOut && (
          <pre
            className="mono"
            style={{
              margin: 0,
              padding: 14,
              borderRadius: 14,
              background: 'rgba(0,0,0,0.55)',
              border: '0.75px solid var(--rim)',
              fontSize: 12,
              overflowX: 'auto',
              maxHeight: 340,
            }}
          >
            {consoleOut}
          </pre>
        )}
      </form>

      <ConfirmModal
        open={confirmReboot}
        title="Khởi động lại Router AX3000"
        message="Toàn bộ mạng Wi-Fi và LAN sẽ tạm ngắt khoảng 1-2 phút. Bạn chắc chắn muốn khởi động lại?"
        confirmText="Khởi động lại"
        destructive
        busy={rebootBusy}
        onCancel={() => setConfirmReboot(false)}
        onConfirm={handleReboot}
      />
    </div>
  );
};
