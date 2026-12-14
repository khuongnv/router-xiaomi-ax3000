import React, { useCallback, useEffect, useState } from 'react';
import { LogOut, Router, Smartphone, Wifi, type LucideIcon } from 'lucide-react';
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
        <div className="brand-icon" style={{ width: 32, height: 32, borderRadius: 10 }}>
          <Router size={17} />
        </div>
        <div style={{ flex: 1, minWidth: 0 }}>
          <div style={{ fontSize: 15, fontWeight: 700, letterSpacing: '-0.01em' }}>Mi Wi-Fi</div>
          <div style={{ fontSize: 11, color: 'var(--text-secondary)' }}>AX3000 • Mac M1 Pro 24/7</div>
        </div>
        <button
          className="btn btn-icon"
          onClick={handleLogout}
          title="Đăng xuất"
          style={{ color: 'var(--danger)' }}
        >
          <LogOut size={15} />
        </button>
      </header>

      {/* Desktop Sidebar */}
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-icon">
            <Router size={20} />
          </div>
          <div>
            <div className="brand-title">Mi Router AX3000</div>
            <div className="brand-sub">Mac M1 Pro • 24/7</div>
          </div>
        </div>

        {NAV_ITEMS.map(({ id, label, icon: Icon }) => (
          <button
            key={id}
            className={`nav-item ${tab === id ? 'active' : ''}`}
            onClick={() => setTab(id)}
          >
            <Icon size={18} />
            <span>{label}</span>
          </button>
        ))}

        <div className="sidebar-footer">
          <div style={{ padding: '0 10px', fontSize: 12, color: 'var(--text-secondary)' }}>
            Tài khoản: <strong style={{ color: 'var(--text)' }}>{auth.user.username}</strong>
          </div>
          <button className="nav-item" onClick={handleLogout} style={{ color: 'var(--danger)' }}>
            <LogOut size={17} />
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
            <Icon size={17} />
            <span>{label}</span>
          </button>
        ))}
      </nav>

      {toast && <div className="toast">{toast}</div>}
    </div>
  );
};

export default App;
