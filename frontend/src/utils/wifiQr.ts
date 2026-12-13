import QRCode from 'qrcode';
import type { WifiBand } from '../types';

export function escapeWifiField(val: string): string {
  return val.replace(/([\\;,:"])/g, '\\$1');
}

export function mapEncryptionToQrType(encryption: string | undefined, password: string): 'WPA' | 'WEP' | 'nopass' {
  const enc = (encryption || '').toLowerCase();
  if (!password || enc === 'none' || enc === 'open') return 'nopass';
  if (enc.includes('wep')) return 'WEP';
  return 'WPA';
}

export function buildWifiQrString(
  ssid: string,
  password: string,
  encryption: string | undefined,
  hidden: boolean,
): string {
  const t = mapEncryptionToQrType(encryption, password);
  const s = escapeWifiField(ssid);
  const p = t === 'nopass' ? '' : escapeWifiField(password);
  const h = hidden ? 'true' : 'false';
  return `WIFI:T:${t};S:${s};P:${p};H:${h};;`;
}

export async function generateWifiQrDataUrl(
  ssid: string,
  password: string,
  encryption: string | undefined,
  hidden: boolean,
): Promise<string> {
  if (!ssid.trim()) return '';
  const payload = buildWifiQrString(ssid.trim(), password, encryption, hidden);
  return QRCode.toDataURL(payload, {
    width: 320,
    margin: 2,
    errorCorrectionLevel: 'M',
    color: { dark: '#000000', light: '#ffffff' },
  });
}

export function bandDisplayLabel(band: WifiBand, index: number): string {
  if (band.ifname === 'wl0') return 'Wi-Fi 5 GHz';
  if (band.ifname === 'wl1') return 'Wi-Fi 2.4 GHz';
  return index === 1 ? 'Wi-Fi 5 GHz' : 'Wi-Fi 2.4 GHz';
}
