import React, { useState } from 'react';
import { Lock, User } from 'lucide-react';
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
      setError(err instanceof Error ? err.message : 'Đăng nhập thất bại');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="login-wrap">
      <div className="surface-card login-card stack" style={{ gap: 20 }}>
        <div className="row" style={{ gap: 12 }}>
          <div className="brand-mark" style={{ width: 40, height: 40, borderRadius: 8 }}>
            <img src="/icon-192.png" alt="Mi Wi-Fi Guard" />
          </div>
          <div>
            <h1 style={{ margin: 0, fontSize: 18, fontWeight: 500, lineHeight: 1.2 }}>Mi Wi-Fi Guard</h1>
            <p className="page-sub" style={{ marginTop: 2 }}>
              Quản trị truy cập Xiaomi AX3000
            </p>
          </div>
        </div>

        <form className="stack" onSubmit={handleSubmit} style={{ gap: 16 }}>
          <div>
            <label className="field-label">Tài khoản</label>
            <div style={{ position: 'relative', display: 'flex', alignItems: 'center' }}>
              <User
                size={16}
                strokeWidth={1.5}
                style={{ position: 'absolute', left: 12, color: 'var(--text-tertiary)', pointerEvents: 'none' }}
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
            <div style={{ position: 'relative', display: 'flex', alignItems: 'center' }}>
              <Lock
                size={16}
                strokeWidth={1.5}
                style={{ position: 'absolute', left: 12, color: 'var(--text-tertiary)', pointerEvents: 'none' }}
              />
              <input
                className="input"
                type="password"
                style={{ paddingLeft: 36 }}
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                autoComplete="current-password"
                placeholder="Nhập mật khẩu"
                autoFocus
                required
              />
            </div>
          </div>

          {error && (
            <div className="pill danger" style={{ padding: '8px 12px', justifyContent: 'flex-start', whiteSpace: 'normal' }}>
              {error}
            </div>
          )}

          <button className="btn btn-primary" type="submit" disabled={loading} style={{ height: 40 }}>
            {loading ? 'Đang xác thực...' : 'Đăng nhập'}
          </button>
        </form>
      </div>
    </div>
  );
};
