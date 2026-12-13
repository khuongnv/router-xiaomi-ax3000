import React, { useCallback, useEffect, useState } from 'react';
import { Activity, ArrowDown, ArrowUp, Cpu, HardDrive, RefreshCw, Users } from 'lucide-react';
import { apiRequest } from '../api/client';
import type { DashboardData } from '../types';
import { formatBytes, formatDuration, formatRelativeTime, formatSpeed } from '../utils/formatters';

export const DashboardPage: React.FC = () => {
  const [data, setData] = useState<DashboardData | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiRequest<DashboardData>('/api/v1/dashboard');
      setData(res);
      setError(null);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Không tải được dữ liệu Dashboard.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    load();
    const id = window.setInterval(() => {
      if (document.visibilityState === 'visible') {
        load();
      }
    }, 3500);
    return () => window.clearInterval(id);
  }, [load]);

  const cpuPct = data?.cpu?.load != null ? `${Math.round(Number(data.cpu.load) * 100)}%` : '—';
  const memPct = data?.mem?.usage != null ? `${Math.round(Number(data.mem.usage) * 100)}%` : '—';

  return (
    <div className="stack">
      <div className="page-header">
        <div>
          <h2 className="page-title">Tổng quan thời gian thực</h2>
          <p className="page-sub">
            {data?.hardware?.platform
              ? `Xiaomi ${data.hardware.platform} • Firmware ${data.hardware.version || '—'} • Uptime ${formatDuration(data.wan.uptime)}`
              : 'Giám sát tốc độ mạng và tài nguyên Router AX3000'}
          </p>
        </div>
        <div className="row">
          {data?.poller && (
            <span className={`pill ${data.poller.running ? 'good' : 'warn'}`}>
              <Activity size={13} />
              Poller 24/7: {data.poller.running ? formatRelativeTime(data.poller.last_poll_at) : 'Tạm dừng'}
            </span>
          )}
          <button className="btn btn-sm" onClick={load} disabled={loading}>
            <RefreshCw size={14} /> Làm mới
          </button>
        </div>
      </div>

      {error && <div className="glass-card pill danger">{error}</div>}

      <div className="grid-4">
        <div className="glass-card">
          <div className="stat-label row" style={{ gap: 6 }}>
            <ArrowDown size={14} color="var(--good)" /> Tải xuống (Download)
          </div>
          <div className="stat-value" style={{ color: 'var(--good)' }}>
            {formatSpeed(data?.wan.downspeed || 0)}
          </div>
          <div className="stat-meta">
            Đỉnh: {formatSpeed(data?.wan.maxdownloadspeed || 0)} • Tổng: {formatBytes(data?.wan.download || 0)}
          </div>
        </div>

        <div className="glass-card">
          <div className="stat-label row" style={{ gap: 6 }}>
            <ArrowUp size={14} color="var(--blue)" /> Tải lên (Upload)
          </div>
          <div className="stat-value" style={{ color: 'var(--blue)' }}>
            {formatSpeed(data?.wan.upspeed || 0)}
          </div>
          <div className="stat-meta">
            Đỉnh: {formatSpeed(data?.wan.maxuploadspeed || 0)} • Tổng: {formatBytes(data?.wan.upload || 0)}
          </div>
        </div>

        <div className="glass-card">
          <div className="stat-label row" style={{ gap: 6 }}>
            <Users size={14} color="var(--accent)" /> Thiết bị kết nối
          </div>
          <div className="stat-value">{data?.online_count ?? '—'}</div>
          <div className="stat-meta">Tổng đã biết trên router: {data?.all_count ?? '—'}</div>
        </div>

        <div className="glass-card">
          <div className="stat-label row" style={{ gap: 6 }}>
            <Cpu size={14} color="var(--warn)" /> CPU & RAM
          </div>
          <div className="stat-value">
            {cpuPct} <span style={{ fontSize: 14, color: 'var(--text-secondary)' }}>/ {memPct}</span>
          </div>
          <div className="stat-meta row" style={{ gap: 5 }}>
            <HardDrive size={12} /> RAM {data?.mem?.total || '—'} • {data?.cpu?.core || 2} nhân
          </div>
        </div>
      </div>

      <div className="glass-card stack">
        <div className="row">
          <h3 style={{ margin: 0, fontSize: 16 }}>Top băng thông theo thời gian thực</h3>
          <div className="spacer" />
          <span style={{ fontSize: 12, color: 'var(--text-secondary)' }}>Cập nhật mỗi 3.5 giây</span>
        </div>
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Thiết bị</th>
                <th>MAC</th>
                <th>Tải xuống</th>
                <th>Tải lên</th>
                <th>Phiên online</th>
              </tr>
            </thead>
            <tbody>
              {(data?.top_devices || []).length === 0 ? (
                <tr>
                  <td colSpan={5} style={{ color: 'var(--text-secondary)' }}>
                    Chưa có thiết bị đang sử dụng băng thông.
                  </td>
                </tr>
              ) : (
                data!.top_devices.map((d, idx) => (
                  <tr key={String(d.mac || idx)}>
                    <td>{String(d.devname || d.name || d.mac || '—')}</td>
                    <td className="mono" style={{ color: 'var(--text-secondary)', fontSize: 12 }}>
                      {String(d.mac || '—')}
                    </td>
                    <td style={{ color: 'var(--good)', fontWeight: 600 }}>
                      {formatSpeed(Number(d.downspeed || 0))}
                    </td>
                    <td style={{ color: 'var(--blue)' }}>{formatSpeed(Number(d.upspeed || 0))}</td>
                    <td style={{ color: 'var(--text-secondary)' }}>{formatDuration(Number(d.online || 0))}</td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>
    </div>
  );
};
