import React, { useCallback, useEffect, useState } from 'react';
import { LogOut, Smartphone, Wifi, type LucideIcon } from 'lucide-react';
import { loadStoredAuth, logout } from './api/client';
import { DevicesPage } from './pages/DevicesPage';
import { LoginPage } from './pages/LoginPage';
import { WifiPage } from './pages/WifiPage';
import type { AuthTokens } from './types';

type TabId = 'devices' | 'wifi';

const NAV_ITEMS: Array<{ id: TabId; label: string; icon: LucideIcon }> = [
  { id: 'devices', label: 'Thiết bị', icon: Smartphone },
  { id: 'wifi', label: 'Wi-Fi', icon: Wifi },
];

export const App: React.FC = () => {
  const [auth, setAuth] = useState<AuthTokens | null>(() => loadStoredAuth());
  const [tab, setTab] = useState<TabId>('devices');
  const [toast, setToast] = useState<string | null>(null);

  const showToast = useCallback((msg: string) => {
    setToast(msg);
  }, []);

  useEffect(() => {
    if (!toast) return;
    const id = window.setTimeout(() => setToast(null), 3500);
    return () => window.clearTimeout(id);
  }, [toast]);

  useEffect(() => {
    const onUnauthorized = () => setAuth(null);
    window.addEventListener('mirouter:unauthorized', onUnauthorized);
    return () => window.removeEventListener('mirouter:unauthorized', onUnauthorized);
  }, []);

  const handleLogout = async () => {
    await logout();
    setAuth(null);
  };

  if (!auth) {
    return <LoginPage onSuccess={setAuth} />;
  }

  return (
    <div className="app-shell">
      {/* Compact Mobile Top Bar */}
      <header className="mobile-topbar">
        <div className="brand-mark">
          <img src="/icon-192.png" alt="Mi Wi-Fi Guard" />
        </div>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div className="brand-title" style={{ fontSize: 15 }}>
            Mi Wi-Fi Guard
          </div>
          <div className="brand-sub" style={{ marginTop: 2 }}>
            <span className="sig-dot good" />
            <span>Xiaomi AX3000</span>
          </div>
        </div>
        <button
          className="btn btn-icon btn-ghost"
          onClick={handleLogout}
          title="Đăng xuất"
          aria-label="Đăng xuất"
        >
          <LogOut size={16} strokeWidth={1.5} />
        </button>
      </header>

      {/* Quiet Graphite Desktop Sidebar */}
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-mark">
            <img src="/icon-192.png" alt="Mi Wi-Fi Guard" />
          </div>
          <div style={{ minWidth: 0 }}>
            <div className="brand-title">Mi Wi-Fi Guard</div>
            <div className="brand-sub">
              <span className="sig-dot good" />
              <span>AX3000 · 24/7</span>
            </div>
          </div>
        </div>

        <div className="nav-section-label">Điều khiển</div>
        <div className="nav-list">
          {NAV_ITEMS.map(({ id, label, icon: Icon }) => (
            <button
              key={id}
              className={`nav-item ${tab === id ? 'active' : ''}`}
              onClick={() => setTab(id)}
            >
              <span className="nav-icon-box">
                <Icon size={16} strokeWidth={1.5} />
              </span>
              <span>{label}</span>
            </button>
          ))}
        </div>

        <div className="sidebar-meta">
          <div className="sidebar-meta-row">
            <span>Bộ định tuyến</span>
            <span className="mono" style={{ color: 'var(--text-secondary)' }}>
              RA80
            </span>
          </div>
          <div className="sidebar-meta-row">
            <span>Lưu trữ</span>
            <span style={{ color: 'var(--text-secondary)' }}>SQLite cục bộ</span>
          </div>
          <div className="sidebar-meta-row">
            <span>Tài khoản</span>
            <span style={{ color: 'var(--text)' }}>{auth.user.username}</span>
          </div>
        </div>

        <div className="sidebar-footer">
          <button className="nav-item" onClick={handleLogout}>
            <span className="nav-icon-box">
              <LogOut size={16} strokeWidth={1.5} />
            </span>
            <span>Đăng xuất</span>
          </button>
        </div>
      </aside>

      <main className="main-content">
        {tab === 'devices' && <DevicesPage onToast={showToast} />}
        {tab === 'wifi' && <WifiPage onToast={showToast} />}
      </main>

      <nav className="mobile-dock" aria-label="Điều hướng chính">
        {NAV_ITEMS.map(({ id, label, icon: Icon }) => (
          <button key={id} className={tab === id ? 'active' : ''} onClick={() => setTab(id)}>
            <Icon size={16} strokeWidth={1.5} />
            <span>{label}</span>
          </button>
        ))}
      </nav>

      {toast && <div className="toast">{toast}</div>}
    </div>
  );
};

export default App;
