import { useState } from 'react';

const API = import.meta.env.VITE_API_URL || '';

async function call(path, { method = 'GET', body, token } = {}) {
  const res = await fetch(`${API}/api/auth${path}`, {
    method,
    headers: {
      ...(body ? { 'content-type': 'application/json' } : {}),
      ...(token ? { authorization: `Bearer ${token}` } : {}),
    },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(data.error || `HTTP ${res.status}`);
  return data;
}

// Token chỉ giữ trong state (bộ nhớ trang): tải lại trang là phải đăng nhập lại.
// Không đặt vào localStorage vì script độc hại (XSS) đọc được; đánh đổi là kém tiện.
export default function AuthBox() {
  const [token, setToken] = useState(null);
  const [user, setUser] = useState(null);
  const [mode, setMode] = useState('login'); // 'login' | 'register'
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);

  async function submit(e) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      if (mode === 'register') await call('/register', { method: 'POST', body: { email, password } });
      const { token: t } = await call('/login', { method: 'POST', body: { email, password } });
      setUser(await call('/me', { token: t }));
      setToken(t);
      setPassword('');
    } catch (err) {
      setError(err.message);
    } finally {
      setBusy(false);
    }
  }

  function logout() {
    setToken(null);
    setUser(null);
    setPassword('');
  }

  if (token && user) {
    return (
      <div className="authbox">
        <span>Xin chào, {user.email}</span>
        <button onClick={logout}>Đăng xuất</button>
      </div>
    );
  }

  return (
    <form className="authbox" onSubmit={submit}>
      <input
        type="email"
        placeholder="Email"
        autoComplete="username"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
        required
      />
      <input
        type="password"
        placeholder="Mật khẩu (≥ 8 ký tự)"
        autoComplete={mode === 'login' ? 'current-password' : 'new-password'}
        minLength={8}
        value={password}
        onChange={(e) => setPassword(e.target.value)}
        required
      />
      <button type="submit" disabled={busy}>{mode === 'login' ? 'Đăng nhập' : 'Đăng ký'}</button>
      <button type="button" className="link" onClick={() => { setMode(mode === 'login' ? 'register' : 'login'); setError(null); }}>
        {mode === 'login' ? 'Chưa có tài khoản?' : 'Đã có tài khoản?'}
      </button>
      {error && <span className="error">{error}</span>}
    </form>
  );
}
