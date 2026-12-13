import React, { useState } from 'react';
import { Lock, Router, User } from 'lucide-react';
import { login } from '../api/client';
import type { AuthTokens } from '../types';

interface LoginPageProps {
  onSuccess: (tokens: AuthTokens) => void;
}

export const LoginPage: React.FC<LoginPageProps> = ({ onSuccess }) => {
  const [username, setUsername] = useState('admin');
  const [password, setPassword] = useState('');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setError(null);
    setLoading(true);
    try {
      const tokens = await login(username.trim(), password);
      onSuccess(tokens);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Đăng nhập thất bại.');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="login-wrap">
      <div className="glass-card login-card stack">
        <div className="row" style={{ gap: 14 }}>
          <div className="brand-icon" style={{ width: 48, height: 48, borderRadius: 16 }}>
            <Router size={24} />
          </div>
          <div>
            <h1 style={{ margin: 0, fontSize: 21 }}>Mi Router AX3000</h1>
            <p className="page-sub">Mac M1 Pro 24/7 • Tailscale Control</p>
          </div>
        </div>

        <form className="stack" onSubmit={handleSubmit}>
          <div>
            <label className="field-label">Tên đăng nhập</label>
            <div style={{ position: 'relative' }}>
              <User
                size={15}
                style={{ position: 'absolute', left: 12, top: 13, color: 'var(--text-secondary)' }}
              />
              <input
                className="input"
                style={{ paddingLeft: 36 }}
                value={username}
                onChange={(e) => setUsername(e.target.value)}
                autoComplete="username"
                required
              />
            </div>
          </div>

          <div>
            <label className="field-label">Mật khẩu</label>
            <div style={{ position: 'relative' }}>
              <Lock
                size={15}
                style={{ position: 'absolute', left: 12, top: 13, color: 'var(--text-secondary)' }}
              />
              <input
                className="input"
                type="password"
                style={{ paddingLeft: 36 }}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                autoComplete="current-password"
                required
              />
            </div>
          </div>

          {error && (
            <div className="pill danger" style={{ borderRadius: 12, padding: '8px 12px', justifyContent: 'flex-start' }}>
              {error}
            </div>
          )}

          <button className="btn btn-primary" type="submit" disabled={loading} style={{ padding: '12px 16px' }}>
            {loading ? 'Đang xác thực...' : 'Đăng nhập'}
          </button>
        </form>
      </div>
    </div>
  );
};
