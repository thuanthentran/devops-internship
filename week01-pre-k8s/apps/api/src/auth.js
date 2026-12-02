import express from 'express';
import crypto from 'node:crypto';
import { promisify } from 'node:util';
import jwt from 'jsonwebtoken';

const scrypt = promisify(crypto.scrypt);

const JWT_SECRET = process.env.JWT_SECRET;
if (!JWT_SECRET) {
  // Thiếu khoá ký thì dừng ngay lúc khởi động, không chạy với cấu hình sai.
  throw new Error('JWT_SECRET is not set');
}
const TOKEN_TTL = '1h';

// Băm mật khẩu bằng scrypt (có sẵn trong Node). Mỗi user một salt ngẫu nhiên,
// lưu dạng "salt:hash" (hex). Không bao giờ lưu mật khẩu thật.
async function hashPassword(password) {
  const salt = crypto.randomBytes(16);
  const hash = await scrypt(password, salt, 64);
  return `${salt.toString('hex')}:${hash.toString('hex')}`;
}

async function verifyPassword(password, stored) {
  const [saltHex, hashHex] = stored.split(':');
  const expected = Buffer.from(hashHex, 'hex');
  const actual = await scrypt(password, Buffer.from(saltHex, 'hex'), expected.length);
  // So sánh thời gian cố định, tránh lộ thông tin qua độ trễ.
  return crypto.timingSafeEqual(actual, expected);
}

// Hash giả để vẫn tốn thời gian băm khi email không tồn tại
// (người ngoài không phân biệt được "sai email" với "sai mật khẩu" qua độ trễ).
const DUMMY_HASH = await hashPassword('dummy-password');

// Middleware: đọc "Authorization: Bearer <token>", kiểm chữ ký và hạn,
// gắn req.user = { id } nếu hợp lệ, không thì 401.
export function requireAuth(req, res, next) {
  const header = req.get('authorization') || '';
  const [scheme, token] = header.split(' ');
  if (scheme !== 'Bearer' || !token) {
    return res.status(401).json({ error: 'missing token' });
  }
  try {
    // Chỉ chấp nhận HS256, không để token tự chọn thuật toán (tấn công alg=none).
    const payload = jwt.verify(token, JWT_SECRET, { algorithms: ['HS256'] });
    req.user = { id: Number(payload.sub) };
    next();
  } catch {
    res.status(401).json({ error: 'invalid or expired token' });
  }
}

export function authRouter(pool, wrap) {
  const router = express.Router();
  router.use(express.json({ limit: '10kb' }));

  const readCredentials = (req) => {
    const email = String(req.body?.email ?? '').trim().toLowerCase();
    const password = String(req.body?.password ?? '');
    return { email, password };
  };

  router.post('/register', wrap(async (req, res) => {
    const { email, password } = readCredentials(req);
    if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) || email.length > 254) {
      return res.status(400).json({ error: 'invalid email' });
    }
    if (password.length < 8 || password.length > 128) {
      return res.status(400).json({ error: 'password must be 8-128 characters' });
    }
    const hash = await hashPassword(password);
    try {
      const { rows } = await pool.query(
        'INSERT INTO users (email, password_hash) VALUES ($1, $2) RETURNING id, email',
        [email, hash],
      );
      res.status(201).json(rows[0]);
    } catch (err) {
      if (err.code === '23505') { // unique_violation: email đã có
        return res.status(409).json({ error: 'email already registered' });
      }
      throw err;
    }
  }));

  router.post('/login', wrap(async (req, res) => {
    const { email, password } = readCredentials(req);
    const { rows } = await pool.query(
      'SELECT id, password_hash FROM users WHERE email = $1',
      [email],
    );
    const user = rows[0];
    const ok = await verifyPassword(password, user ? user.password_hash : DUMMY_HASH);
    if (!user || !ok) {
      return res.status(401).json({ error: 'invalid email or password' });
    }
    const token = jwt.sign({}, JWT_SECRET, {
      algorithm: 'HS256',
      subject: String(user.id),
      expiresIn: TOKEN_TTL,
    });
    res.json({ token, expiresIn: TOKEN_TTL });
  }));

  router.get('/me', requireAuth, wrap(async (req, res) => {
    const { rows } = await pool.query(
      'SELECT id, email, created_at FROM users WHERE id = $1',
      [req.user.id],
    );
    if (!rows[0]) return res.status(401).json({ error: 'user no longer exists' });
    res.json(rows[0]);
  }));

  return router;
}
