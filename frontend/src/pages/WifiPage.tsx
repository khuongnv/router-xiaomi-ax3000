import React, { useCallback, useEffect, useState } from 'react';
import { Check, Copy, Download, Eye, EyeOff, QrCode, RefreshCw, Save, X } from 'lucide-react';
import { apiRequest } from '../api/client';
import { ConfirmModal } from '../components/ConfirmModal';
import type { WifiBand } from '../types';
import { generateWifiQrDataUrl } from '../utils/wifiQr';

interface WifiPageProps {
  onToast: (msg: string) => void;
}

interface QrShareData {
  label: string;
  ssid: string;
  password: string;
  encryption: string;
  hidden: boolean;
  dataUrl: string;
}

export const WifiPage: React.FC<WifiPageProps> = ({ onToast }) => {
  const [bands, setBands] = useState<WifiBand[]>([]);
  const [bsd, setBsd] = useState(false);
  const [loading, setLoading] = useState(true);
  const [confirmSave, setConfirmSave] = useState<{ index: number; payload: Record<string, unknown>; label: string } | null>(null);
  const [saving, setSaving] = useState(false);
  const [qrModal, setQrModal] = useState<QrShareData | null>(null);
  const [modalShowPwd, setModalShowPwd] = useState(false);
  const [copied, setCopied] = useState(false);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const res = await apiRequest<{ bsd: boolean; bands: WifiBand[] }>('/api/v1/wifi');
      setBands(res.bands || []);
      setBsd(Boolean(res.bsd));
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Không tải được cấu hình Wi-Fi.');
    } finally {
      setLoading(false);
    }
  }, [onToast]);

  useEffect(() => {
    load();
  }, [load]);

  const applySave = async () => {
    if (!confirmSave) return;
    setSaving(true);
    try {
      await apiRequest('/api/v1/wifi', {
        method: 'PUT',
        body: JSON.stringify(confirmSave.payload),
      });
      onToast(`Đã áp dụng cấu hình ${confirmSave.label}.`);
      setConfirmSave(null);
      window.setTimeout(load, 2500);
    } catch (e) {
      onToast(e instanceof Error ? e.message : 'Cập nhật Wi-Fi thất bại.');
    } finally {
      setSaving(false);
    }
  };

  const handleCopyPassword = async (pwd: string) => {
    try {
      await navigator.clipboard.writeText(pwd);
      setCopied(true);
      onToast('Đã sao chép mật khẩu Wi-Fi.');
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      onToast('Không thể sao chép tự động trên trình duyệt này.');
    }
  };

  const handleDownloadQr = (qr: QrShareData) => {
    const a = document.createElement('a');
    a.href = qr.dataUrl;
    const safeName = qr.ssid.replace(/[^a-zA-Z0-9_-]+/g, '_') || 'wifi';
    a.download = `WiFi-QR-${safeName}.png`;
    a.click();
  };

  return (
    <div className="stack">
      <div className="page-header">
        <div>
          <h2 className="page-title">Wi-Fi</h2>
          <p className="page-sub">Cấu hình băng tần 2.4 GHz, 5 GHz và chia sẻ mã QR cục bộ</p>
        </div>
        <div className="row" style={{ gap: 12 }}>
          <span className="status-item" style={{ fontSize: 13, color: 'var(--text-secondary)' }}>
            <span className={`sig-dot ${bsd ? 'good' : ''}`} />
            Band Steering: {bsd ? 'Bật' : 'Tắt'}
          </span>
          <button className="btn btn-sm" onClick={load} disabled={loading}>
            <RefreshCw size={16} strokeWidth={1.5} className={loading ? 'spin' : ''} /> Làm mới
          </button>
        </div>
      </div>

      {loading ? (
        <div className="glass-card" style={{ color: 'var(--text-secondary)' }}>
          Đang tải thông số Wi-Fi từ Router...
        </div>
      ) : (
        <div className="grid-2">
          {bands.map((band, i) => (
            <WifiBandCard
              key={band.ifname || i}
              band={band}
              index={band.ifname === 'wl0' ? 2 : i + 1}
              onRequestSave={(payload, label) => setConfirmSave({ index: i + 1, payload, label })}
              onOpenQr={(qr) => {
                setModalShowPwd(false);
                setCopied(false);
                setQrModal(qr);
              }}
              onCopyPassword={handleCopyPassword}
            />
          ))}
        </div>
      )}

      <ConfirmModal
        open={Boolean(confirmSave)}
        title="Xác nhận thay đổi Wi-Fi"
        message={`Áp dụng thay đổi cho ${confirmSave?.label}? Các thiết bị đang kết nối có thể gián đoạn vài giây.`}
        confirmText="Áp dụng"
        busy={saving}
        onCancel={() => setConfirmSave(null)}
        onConfirm={applySave}
      />

      {/* Fullscreen-friendly Wi-Fi QR Share Modal */}
      {qrModal && (
        <div className="backdrop" onClick={() => setQrModal(null)}>
          <div className="modal stack" style={{ maxWidth: 400, alignItems: 'center', textAlign: 'center' }} onClick={(e) => e.stopPropagation()}>
            <div className="row" style={{ width: '100%' }}>
              <span className="pill accent">
                <QrCode size={13} /> {qrModal.label}
              </span>
              <div className="spacer" />
              <button className="btn btn-sm" onClick={() => setQrModal(null)} aria-label="Đóng">
                <X size={15} />
              </button>
            </div>

            <div>
              <h3 style={{ margin: '4px 0 2px', fontSize: 20 }}>{qrModal.ssid}</h3>
              <div style={{ fontSize: 12.5, color: 'var(--text-secondary)' }}>
                Mở Camera trên iPhone hoặc Android để quét & kết nối Wi-Fi ngay
              </div>
            </div>

            <div
              style={{
                background: '#ffffff',
                padding: 14,
                borderRadius: 20,
                boxShadow: '0 12px 32px rgba(0, 0, 0, 0.5)',
              }}
            >
              <img
                src={qrModal.dataUrl}
                alt={`QR Wi-Fi ${qrModal.ssid}`}
                style={{ width: 240, height: 240, display: 'block' }}
              />
            </div>

            {qrModal.password && (
              <div
                className="row"
                style={{
                  width: '100%',
                  padding: '9px 12px',
                  borderRadius: 14,
                  background: 'rgba(255,255,255,0.05)',
                  border: '0.75px solid var(--rim)',
                  fontSize: 13,
                }}
              >
                <span style={{ color: 'var(--text-secondary)' }}>Mật khẩu:</span>
                <span className="mono" style={{ fontWeight: 600, flex: 1, textAlign: 'left' }}>
                  {modalShowPwd ? qrModal.password : '•'.repeat(Math.min(12, qrModal.password.length))}
                </span>
                <button className="btn btn-sm" onClick={() => setModalShowPwd((v) => !v)} title="Ẩn/hiện mật khẩu">
                  {modalShowPwd ? <EyeOff size={14} /> : <Eye size={14} />}
                </button>
              </div>
            )}

            <div className="row" style={{ width: '100%' }}>
              {qrModal.password && (
                <button
                  className="btn"
                  style={{ flex: 1 }}
                  onClick={() => handleCopyPassword(qrModal.password)}
                >
                  {copied ? <Check size={15} color="var(--good)" /> : <Copy size={15} />}
                  {copied ? 'Đã sao chép' : 'Chép mật khẩu'}
                </button>
              )}
              <button className="btn btn-primary" style={{ flex: 1 }} onClick={() => handleDownloadQr(qrModal)}>
                <Download size={15} /> Tải ảnh QR
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};

interface WifiBandCardProps {
  band: WifiBand;
  index: number;
  onRequestSave: (payload: Record<string, unknown>, label: string) => void;
  onOpenQr: (qr: QrShareData) => void;
  onCopyPassword: (pwd: string) => void;
}

const WifiBandCard: React.FC<WifiBandCardProps> = ({
  band,
  index,
  onRequestSave,
  onOpenQr,
  onCopyPassword,
}) => {
  const is5G = index === 2;
  const label = is5G ? 'Wi-Fi 5 GHz' : 'Wi-Fi 2.4 GHz';
  const [on, setOn] = useState(String(band.status) === '1');
  const [ssid, setSsid] = useState(band.ssid || '');
  const [pwd, setPwd] = useState(band.password || '');
  const [showPwd, setShowPwd] = useState(false);
  const [channel, setChannel] = useState(String(band.channel ?? '0'));
  const [txpwr, setTxpwr] = useState(band.txpwr || 'max');
  const [hidden, setHidden] = useState(String(band.hidden) === '1');
  const [qrUrl, setQrUrl] = useState<string>('');

  useEffect(() => {
    setOn(String(band.status) === '1');
    setSsid(band.ssid || '');
    setPwd(band.password || '');
    setChannel(String(band.channel ?? '0'));
    setTxpwr(band.txpwr || 'max');
    setHidden(String(band.hidden) === '1');
  }, [band]);

  // Generate offline QR code whenever SSID / password / encryption / hidden changes
  useEffect(() => {
    if (!ssid.trim()) {
      setQrUrl('');
      return;
    }
    let active = true;
    generateWifiQrDataUrl(ssid.trim(), pwd, band.encryption, hidden)
      .then((url) => {
        if (active) setQrUrl(url);
      })
      .catch(() => {
        if (active) setQrUrl('');
      });
    return () => {
      active = false;
    };
  }, [ssid, pwd, band.encryption, hidden]);

  const handleSave = (e: React.FormEvent) => {
    e.preventDefault();
    onRequestSave(
      {
        wifi_index: index,
        on,
        ssid,
        pwd,
        encryption: band.encryption || 'psk2',
        channel,
        bandwidth: String(band.bandwidth ?? '0'),
        txpwr,
        hidden,
      },
      label,
    );
  };

  const openShareModal = () => {
    if (!qrUrl) return;
    onOpenQr({
      label,
      ssid: ssid.trim(),
      password: pwd,
      encryption: band.encryption || 'psk2',
      hidden,
      dataUrl: qrUrl,
    });
  };

  return (
    <form className="surface-card stack" onSubmit={handleSave}>
      <div className="row">
        <span className="status-item" style={{ fontSize: 15, fontWeight: 500, color: 'var(--text)' }}>
          <span className={`sig-dot ${on ? (is5G ? 'blue' : 'accent') : ''}`} />
          <span>{label}</span>
        </span>
        <div className="spacer" />
        <label className="ios-switch">
          <span style={{ color: on ? 'var(--text-secondary)' : 'var(--text-tertiary)' }}>
            {on ? 'Đang phát' : 'Đã tắt'}
          </span>
          <input type="checkbox" checked={on} onChange={(e) => setOn(e.target.checked)} />
          <span className="ios-switch-track">
            <span className="ios-switch-thumb" />
          </span>
        </label>
      </div>

      {/* Inline QR Share Strip */}
      {qrUrl && (
        <div className="wifi-qr-strip" style={{ opacity: on ? 1 : 0.45 }}>
          <button
            type="button"
            className="wifi-qr-thumb"
            onClick={openShareModal}
            title="Phóng to mã QR"
          >
            <img src={qrUrl} alt={`QR ${ssid}`} style={{ width: 84, height: 84, display: 'block' }} />
          </button>

          <div style={{ flex: 1, minWidth: 0 }}>
            <div style={{ fontWeight: 500, fontSize: 15, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
              {ssid}
            </div>
            <div style={{ fontSize: 12, color: 'var(--text-tertiary)', marginTop: 4 }}>
              {on ? 'Quét mã để kết nối nhanh' : 'Băng tần hiện đang tắt'}
            </div>
            <div className="row-wrap" style={{ marginTop: 12, gap: 8 }}>
              <button type="button" className="btn btn-sm btn-primary" onClick={openShareModal}>
                <QrCode size={16} strokeWidth={1.5} /> Phóng to QR
              </button>
              {pwd && (
                <button type="button" className="btn btn-sm" onClick={() => onCopyPassword(pwd)}>
                  <Copy size={16} strokeWidth={1.5} /> Chép mật khẩu
                </button>
              )}
            </div>
          </div>
        </div>
      )}

      <div>
        <label className="field-label">Tên Wi-Fi (SSID)</label>
        <input className="input" value={ssid} onChange={(e) => setSsid(e.target.value)} disabled={!on} required />
      </div>

      <div>
        <label className="field-label">Mật khẩu Wi-Fi</label>
        <div className="row">
          <input
            className="input"
            type={showPwd ? 'text' : 'password'}
            value={pwd}
            onChange={(e) => setPwd(e.target.value)}
            disabled={!on}
          />
          <button type="button" className="btn btn-sm" onClick={() => setShowPwd((v) => !v)}>
            {showPwd ? <EyeOff size={15} /> : <Eye size={15} />}
          </button>
        </div>
      </div>

      <details className="advanced-details">
        <summary>
          <span>Cài đặt nâng cao (Kênh, công suất, ẩn Wi-Fi)</span>
          <span style={{ fontSize: 11.5, color: 'var(--text-tertiary)' }}>Chạm để mở</span>
        </summary>
        <div className="stack" style={{ marginTop: 10 }}>
          <div className="grid-2">
            <div>
              <label className="field-label">Kênh (0 = Tự động)</label>
              <input className="input" value={channel} onChange={(e) => setChannel(e.target.value)} disabled={!on} />
            </div>
            <div>
              <label className="field-label">Công suất phát</label>
              <select className="select" value={txpwr} onChange={(e) => setTxpwr(e.target.value)} disabled={!on}>
                <option value="min">Thấp (min)</option>
                <option value="mid">Trung bình (mid)</option>
                <option value="max">Cao nhất (max)</option>
              </select>
            </div>
          </div>

          <label className="ios-switch" style={{ justifyContent: 'space-between', color: 'var(--text-secondary)' }}>
            <span>Ẩn tên Wi-Fi (Hidden SSID)</span>
            <input type="checkbox" checked={hidden} onChange={(e) => setHidden(e.target.checked)} disabled={!on} />
            <span className="ios-switch-track">
              <span className="ios-switch-thumb" />
            </span>
          </label>
        </div>
      </details>

      <button className="btn btn-primary" type="submit">
        <Save size={15} /> Lưu {label}
      </button>
    </form>
  );
};
