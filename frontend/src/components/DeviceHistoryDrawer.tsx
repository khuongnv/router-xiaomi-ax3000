import React, { useEffect, useState } from 'react';
import { CheckCircle2, Clock, Edit3, History, ShieldCheck, ShieldOff, Timer, Trash2, X } from 'lucide-react';
import { apiRequest } from '../api/client';
import type { DeviceEvent, DeviceItem, OperationLog } from '../types';
import { eventLabel, formatDateTime, formatDuration, operationActionLabel } from '../utils/formatters';

interface DeviceHistoryDrawerProps {
  device: DeviceItem | null;
  onClose: () => void;
  onApprove?: (d: DeviceItem) => void;
  onTimer?: (d: DeviceItem) => void;
  onTogglePolicy?: (d: DeviceItem, targetMode: 'permanent' | 'blocked') => void;
  onRename?: (d: DeviceItem) => void;
  onDelete?: (d: DeviceItem) => void;
}

export const DeviceHistoryDrawer: React.FC<DeviceHistoryDrawerProps> = ({
  device,
  onClose,
  onApprove,
  onTimer,
  onTogglePolicy,
  onRename,
  onDelete,
}) => {
  const [events, setEvents] = useState<DeviceEvent[]>([]);
  const [operations, setOperations] = useState<OperationLog[]>([]);
  const [section, setSection] = useState<'operations' | 'events'>('operations');
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    if (!device) return;
    let active = true;
    setLoading(true);
    apiRequest<{ events: DeviceEvent[]; operations: OperationLog[] }>(
      `/api/v1/devices/${encodeURIComponent(device.mac)}/history?limit=80`,
    )
      .then((res) => {
        if (active) {
          setEvents(res.events || []);
          setOperations(res.operations || []);
        }
      })
      .catch(() => {
        if (active) {
          setEvents([]);
          setOperations([]);
        }
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [device]);

  if (!device) return null;

  const isManaged = device.management_status === 'managed';

  return (
    <div className="drawer-backdrop" onClick={onClose}>
      <div className="drawer" onClick={(e) => e.stopPropagation()}>
        <div className="sheet-handle" />

        <div className="row">
          <div style={{ flex: 1, minWidth: 0 }}>
            <h3 style={{ margin: 0, fontSize: 18, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              {device.display_name}
            </h3>
            <div className="mono" style={{ fontSize: 12, color: 'var(--text-secondary)', marginTop: 2 }}>
              {device.mac} {device.ips[0] ? `• ${device.ips[0]}` : ''}
            </div>
          </div>
          <button className="btn btn-icon" onClick={onClose} aria-label="Đóng">
            <X size={16} />
          </button>
        </div>

        {/* Quick Actions Grid (super easy to tap on mobile) */}
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 8 }}>
          {!isManaged && onApprove && (
            <button
              className="btn btn-primary"
              style={{ gridColumn: '1 / -1' }}
              onClick={() => {
                onClose();
                onApprove(device);
              }}
            >
              <CheckCircle2 size={15} /> Thêm vào quản lý
            </button>
          )}

          {isManaged && onTimer && (
            <button
              className="btn"
              style={{ borderColor: 'rgba(255, 159, 10, 0.45)', color: '#ffd166' }}
              onClick={() => {
                onClose();
                onTimer(device);
              }}
            >
              <Timer size={15} /> {device.access_expires_at && device.desired_allowed ? 'Gia hạn giờ' : 'Hẹn giờ 2g'}
            </button>
          )}

          {isManaged && onTogglePolicy && (
            <button
              className={`btn ${device.desired_allowed ? 'btn-danger' : 'btn-good'}`}
              onClick={() => {
                onClose();
                onTogglePolicy(device, device.desired_allowed ? 'blocked' : 'permanent');
              }}
            >
              {device.desired_allowed ? <ShieldOff size={15} /> : <ShieldCheck size={15} />}
              {device.desired_allowed ? 'Chặn Wi-Fi' : 'Cho phép'}
            </button>
          )}

          {isManaged && onRename && (
            <button
              className="btn"
              onClick={() => {
                onClose();
                onRename(device);
              }}
            >
              <Edit3 size={15} /> Đổi tên & ghi chú
            </button>
          )}

          {onDelete && (
            <button
              className="btn btn-danger"
              style={!isManaged ? { gridColumn: '1 / -1' } : undefined}
              onClick={() => {
                onClose();
                onDelete(device);
              }}
            >
              <Trash2 size={15} /> Xóa thiết bị
            </button>
          )}
        </div>

        {/* Compact Info Summary */}
        <div className="glass-card stack" style={{ padding: 13, gap: 7 }}>
          {device.notes && (
            <div className="row" style={{ fontSize: 12.5 }}>
              <span style={{ color: 'var(--text-secondary)' }}>Ghi chú</span>
              <div className="spacer" />
              <span>{device.notes}</span>
            </div>
          )}
          {device.origin_name && device.origin_name !== device.display_name && (
            <div className="row" style={{ fontSize: 12.5 }}>
              <span style={{ color: 'var(--text-secondary)' }}>Tên gốc</span>
              <div className="spacer" />
              <span>{device.origin_name}</span>
            </div>
          )}
          <div className="row" style={{ fontSize: 12.5 }}>
            <span style={{ color: 'var(--text-secondary)' }}>Hoạt động gần nhất</span>
            <div className="spacer" />
            <span>{device.online ? 'Đang online' : formatDateTime(device.last_seen_at)}</span>
          </div>
          <div className="row" style={{ fontSize: 12.5 }}>
            <span style={{ color: 'var(--text-secondary)' }}>Tổng thời gian 24/7</span>
            <div className="spacer" />
            <strong>{formatDuration(device.total_online_seconds)}</strong>
          </div>
          <div className="row" style={{ fontSize: 12.5 }}>
            <span style={{ color: 'var(--text-secondary)' }}>DB / Router</span>
            <div className="spacer" />
            <span>
              {device.desired_allowed ? 'Cho phép' : 'Chặn'} / {device.router_whitelisted ? 'Có WL' : 'Không WL'}
            </span>
          </div>
        </div>

        <div className="filter-bar">
          <button
            className={`filter-tab ${section === 'operations' ? 'active' : ''}`}
            onClick={() => setSection('operations')}
          >
            <History size={13} style={{ marginRight: 5, verticalAlign: -2 }} />
            Thao tác ({operations.length})
          </button>
          <button
            className={`filter-tab ${section === 'events' ? 'active' : ''}`}
            onClick={() => setSection('events')}
          >
            <Clock size={13} style={{ marginRight: 5, verticalAlign: -2 }} />
            Online/Offline ({events.length})
          </button>
        </div>

        {loading ? (
          <div style={{ color: 'var(--text-secondary)', fontSize: 13 }}>Đang tải từ SQLite...</div>
        ) : section === 'operations' ? (
          operations.length === 0 ? (
            <div className="glass-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
              Chưa có lịch sử thao tác quản trị nào cho thiết bị này.
            </div>
          ) : (
            <div className="stack" style={{ gap: 8 }}>
              {operations.map((op) => {
                const meta = operationActionLabel(op.action);
                return (
                  <div
                    key={op.id}
                    style={{
                      padding: '10px 12px',
                      borderRadius: 14,
                      border: '0.75px solid var(--rim)',
                      background: 'rgba(255,255,255,0.03)',
                    }}
                  >
                    <div className="row">
                      <span className={`pill ${meta.tone}`}>{meta.label}</span>
                      <div className="spacer" />
                      <span style={{ fontSize: 11.5, color: 'var(--text-secondary)' }}>
                        {formatDateTime(op.created_at)}
                      </span>
                    </div>
                    <div style={{ fontSize: 13, marginTop: 6 }}>{op.summary}</div>
                    <div style={{ fontSize: 11.5, color: 'var(--text-tertiary)', marginTop: 4 }}>
                      Thực hiện bởi: {op.actor}
                    </div>
                  </div>
                );
              })}
            </div>
          )
        ) : events.length === 0 ? (
          <div className="glass-card" style={{ color: 'var(--text-secondary)', fontSize: 13 }}>
            Chưa có sự kiện kết nối nào được ghi nhận.
          </div>
        ) : (
          <div className="stack" style={{ gap: 8 }}>
            {events.map((ev) => {
              const meta = eventLabel(ev.event_type);
              return (
                <div
                  key={ev.id}
                  style={{
                    padding: '10px 12px',
                    borderRadius: 14,
                    border: '0.75px solid var(--rim)',
                    background: 'rgba(255,255,255,0.03)',
                  }}
                >
                  <div className="row">
                    <span className={`pill ${meta.tone}`}>{meta.label}</span>
                    <div className="spacer" />
                    <span style={{ fontSize: 11.5, color: 'var(--text-secondary)' }}>
                      {formatDateTime(ev.created_at)}
                    </span>
                  </div>
                  {ev.actor && ev.actor !== 'poller' && (
                    <div style={{ fontSize: 11.5, color: 'var(--text-tertiary)', marginTop: 5 }}>
                      Bởi: {ev.actor}
                    </div>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </div>
    </div>
  );
};
