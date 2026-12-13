import React, { useEffect, useMemo, useState } from 'react';
import {
  Check,
  CheckCircle2,
  Copy,
  Eye,
  EyeOff,
  Hourglass,
  Lock,
  QrCode,
  RefreshCw,
  Sparkles,
  Timer,
  Wifi,
  X,
} from 'lucide-react';
import { apiRequest } from '../api/client';
import type { PairingStatus, WifiBand } from '../types';
import { formatCountdown } from '../utils/formatters';
import { bandDisplayLabel, generateWifiQrDataUrl } from '../utils/wifiQr';

export interface PairingCandidateItem {
  mac: string;
  name: string;
  origin_name: string;
  display_name: string;
  ips: string[];
  is_randomized_mac: boolean;
}

interface PairingQrModalProps {
  open: boolean;
  pairing: PairingStatus | null;
  liveRemainingSeconds: number;
  scanning: boolean;
  busyMac: string | null;
  onClose: () => void;
  onScanNow: () => void;
  onStopPairing: () => void;
  onApproveCustom: (c: PairingCandidateItem) => void;
  onQuickAllow2Hours: (c: PairingCandidateItem) => void;
  onToast: (msg: string) => void;
}

export const PairingQrModal: React.FC<PairingQrModalProps> = ({
  open,
  pairing,
  liveRemainingSeconds,
  scanning,
  busyMac,
  onClose,
  onScanNow,
  onStopPairing,
  onApproveCustom,
  onQuickAllow2Hours,
  onToast,
}) => {
  const [bands, setBands] = useState<WifiBand[]>([]);
  const [bsd, setBsd] = useState(false);
  const [wifiLoading, setWifiLoading] = useState(false);
  const [selectedBandIdx, setSelectedBandIdx] = useState(0);
  const [qrUrl, setQrUrl] = useState('');
  const [showPwd, setShowPwd] = useState(false);
  const [copied, setCopied] = useState(false);

  // Fetch Wi-Fi SSID/password once when modal opens (cached while mounted)
  useEffect(() => {
    if (!open || bands.length > 0) return;
    let active = true;
    setWifiLoading(true);
    apiRequest<{ bsd: boolean; bands: WifiBand[] }>('/api/v1/wifi')
      .then((res) => {
        if (!active) return;
        const activeBands = (res.bands || []).filter((b) => String(b.status) === '1' && b.ssid);
        const list = activeBands.length > 0 ? activeBands : res.bands || [];
        setBands(list);
        setBsd(Boolean(res.bsd));
        // Prefer 5GHz (wl0) if available and distinct
        const idx5 = list.findIndex((b) => b.ifname === 'wl0');
        setSelectedBandIdx(idx5 >= 0 ? idx5 : 0);
      })
      .catch(() => {
        if (active) setBands([]);
      })
      .finally(() => {
        if (active) setWifiLoading(false);
      });
    return () => {
      active = false;
    };
  }, [open, bands.length]);

  // Deduplicate when Band Steering (bsd=true) uses the exact same SSID & password on both bands
  const displayBands = useMemo(() => {
    if (!bsd || bands.length <= 1) return bands;
    const first = bands[0];
    const allSame = bands.every((b) => b.ssid === first.ssid && b.password === first.password);
    return allSame ? [first] : bands;
  }, [bands, bsd]);

  const currentBand = displayBands[Math.min(selectedBandIdx, Math.max(0, displayBands.length - 1))] || null;

  useEffect(() => {
    if (!open || !currentBand?.ssid) {
      setQrUrl('');
      return;
    }
    let active = true;
    generateWifiQrDataUrl(
      currentBand.ssid,
      currentBand.password || '',
      currentBand.encryption,
      String(currentBand.hidden) === '1',
    )
      .then((url) => {
        if (active) setQrUrl(url);
      })
      .catch(() => {
        if (active) setQrUrl('');
      });
    return () => {
      active = false;
    };
  }, [open, currentBand]);

  if (!open || !pairing?.active) return null;

  const candidates = pairing.candidates || [];

  const handleCopy = async () => {
    if (!currentBand?.password) return;
    try {
      await navigator.clipboard.writeText(currentBand.password);
      setCopied(true);
      onToast('Đã sao chép mật khẩu Wi-Fi.');
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      onToast('Không thể sao chép tự động trên trình duyệt này.');
    }
  };

  return (
    <div className="backdrop" onClick={onClose}>
      <div
        className="modal stack"
        style={{ maxWidth: 660, maxHeight: '92vh', overflowY: 'auto' }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Header */}
        <div className="row-wrap">
          <span className="pill warn">
            <Sparkles size={13} /> Đang mở ghép nối thiết bị mới
          </span>
          <span className="countdown-pill">
            <Hourglass size={12} /> Còn {formatCountdown(liveRemainingSeconds)}
          </span>
          <div className="spacer" />
          <button className="btn btn-sm" onClick={onClose} aria-label="Thu gọn">
            <X size={15} />
          </button>
        </div>

        {/* Step 1: Wi-Fi QR Code */}
        <div
          className="glass-card"
          style={{
            padding: 16,
            background: 'rgba(255, 255, 255, 0.03)',
            display: 'flex',
            gap: 16,
            flexWrap: 'wrap',
            alignItems: 'center',
          }}
        >
          <div style={{ flex: '0 0 auto', margin: '0 auto' }}>
            {wifiLoading ? (
              <div
                style={{
                  width: 196,
                  height: 196,
                  borderRadius: 18,
                  background: 'rgba(255,255,255,0.06)',
                  display: 'grid',
                  placeItems: 'center',
                  fontSize: 12,
                  color: 'var(--text-secondary)',
                }}
              >
                Đang tạo QR Wi-Fi...
              </div>
            ) : qrUrl ? (
              <div style={{ background: '#fff', padding: 10, borderRadius: 18 }}>
                <img src={qrUrl} alt="QR kết nối Wi-Fi" style={{ width: 176, height: 176, display: 'block' }} />
              </div>
            ) : (
              <div
                style={{
                  width: 196,
                  height: 196,
                  borderRadius: 18,
                  background: 'rgba(255,255,255,0.05)',
                  display: 'grid',
                  placeItems: 'center',
                  fontSize: 12,
                  color: 'var(--text-secondary)',
                  padding: 14,
                  textAlign: 'center',
                }}
              >
                Không đọc được thông tin Wi-Fi để tạo QR
              </div>
            )}
          </div>

          <div className="stack" style={{ flex: '1 1 260px', gap: 10 }}>
            <div className="row-wrap" style={{ gap: 6 }}>
              <span className="pill blue">
                <QrCode size={12} /> Bước 1: Quét QR vào Wi-Fi
              </span>
              {bsd && <span className="pill good">2.4G + 5G gộp chung</span>}
            </div>

            {displayBands.length > 1 && (
              <div className="row-wrap" style={{ gap: 6 }}>
                {displayBands.map((b, idx) => (
                  <button
                    key={b.ifname || idx}
                    type="button"
                    className={`sub-pill ${idx === selectedBandIdx ? 'active' : ''}`}
                    onClick={() => setSelectedBandIdx(idx)}
                  >
                    <Wifi size={11} style={{ marginRight: 4, verticalAlign: -1 }} />
                    {bandDisplayLabel(b, idx)}
                  </button>
                ))}
              </div>
            )}

            <div>
              <div style={{ fontSize: 17, fontWeight: 700 }}>{currentBand?.ssid || '—'}</div>
              <div style={{ fontSize: 12.5, color: 'var(--text-secondary)', marginTop: 3 }}>
                Đưa máy mới quét mã QR bên cạnh để tự kết nối Wi-Fi (cửa Whitelist đang tạm mở, tự khóa sau khi hết
                giờ).
              </div>
            </div>

            {currentBand?.password && (
              <div
                className="row"
                style={{
                  padding: '7px 10px',
                  borderRadius: 12,
                  background: 'rgba(0,0,0,0.4)',
                  border: '0.75px solid var(--rim)',
                  fontSize: 12.5,
                }}
              >
                <span className="mono" style={{ flex: 1 }}>
                  {showPwd ? currentBand.password : '•'.repeat(Math.min(12, currentBand.password.length))}
                </span>
                <button
                  type="button"
                  className="btn btn-sm"
                  onClick={() => setShowPwd((v) => !v)}
                  title="Ẩn/hiện mật khẩu"
                >
                  {showPwd ? <EyeOff size={13} /> : <Eye size={13} />}
                </button>
                <button type="button" className="btn btn-sm" onClick={handleCopy} title="Chép mật khẩu">
                  {copied ? <Check size={13} color="var(--good)" /> : <Copy size={13} />}
                </button>
              </div>
            )}
          </div>
        </div>

        {/* Step 2: Live Incoming Candidates */}
        <div className="stack" style={{ gap: 8 }}>
          <div className="row-wrap">
            <span className="pill accent">Bước 2: Thiết bị mới vừa kết nối ({candidates.length})</span>
            <div className="spacer" />
            <button type="button" className="btn btn-sm" onClick={onScanNow} disabled={scanning}>
              <RefreshCw size={13} className={scanning ? 'spin' : ''} />
              {scanning ? 'Đang quét...' : 'Quét ngay'}
            </button>
          </div>

          {candidates.length === 0 ? (
            <div
              style={{
                padding: '16px 14px',
                borderRadius: 16,
                border: '0.75px dashed var(--rim-strong)',
                textAlign: 'center',
                fontSize: 13,
                color: 'var(--text-secondary)',
              }}
            >
              Đang chờ thiết bị mới quét mã QR và kết nối Wi-Fi (tự kiểm tra mỗi 5 giây)...
            </div>
          ) : (
            <div className="stack" style={{ gap: 8 }}>
              {candidates.map((c) => (
                <div
                  key={c.mac}
                  className="row-wrap"
                  style={{
                    padding: '10px 12px',
                    borderRadius: 14,
                    background: 'rgba(52, 199, 89, 0.08)',
                    border: '0.75px solid rgba(52, 199, 89, 0.35)',
                  }}
                >
                  <div style={{ flex: 1, minWidth: 160 }}>
                    <div className="row-wrap" style={{ gap: 6 }}>
                      <strong>{c.display_name}</strong>
                      {c.is_randomized_mac && <span className="pill warn">MAC ngẫu nhiên</span>}
                    </div>
                    <div className="mono" style={{ fontSize: 11.5, color: 'var(--text-secondary)', marginTop: 2 }}>
                      {c.mac} {c.ips[0] ? `• ${c.ips[0]}` : ''}
                    </div>
                  </div>
                  <div className="row-wrap" style={{ gap: 6 }}>
                    <button
                      type="button"
                      className="btn btn-sm"
                      disabled={busyMac === c.mac}
                      onClick={() => onQuickAllow2Hours(c)}
                      style={{ borderColor: 'rgba(255, 159, 10, 0.5)', color: '#ffd166' }}
                    >
                      <Timer size={13} /> Cho phép 2g
                    </button>
                    <button
                      type="button"
                      className="btn btn-sm btn-good"
                      disabled={busyMac === c.mac}
                      onClick={() => onApproveCustom(c)}
                    >
                      <CheckCircle2 size={13} /> Thêm quản lý
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>

        {/* Footer */}
        <div className="row-wrap" style={{ justifyContent: 'space-between', paddingTop: 4 }}>
          <span style={{ fontSize: 12, color: 'var(--text-secondary)' }}>
            Mac M1 Pro tự khóa lại Whitelist khi hết giờ kể cả khi đóng trang.
          </span>
          <div className="row">
            <button type="button" className="btn" onClick={onClose}>
              Thu gọn
            </button>
            <button type="button" className="btn btn-danger" onClick={onStopPairing}>
              <Lock size={14} /> Khóa Whitelist ngay
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
