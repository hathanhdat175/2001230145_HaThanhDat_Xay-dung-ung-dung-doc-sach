const express = require('express');
const bcrypt = require('bcryptjs');
const jwt = require('jsonwebtoken');
const config = require('../config');
const db = require('../db');
const { signToken, authenticate } = require('../middleware/auth');
const { rateLimit } = require('../middleware/rate-limit');
const { toUser } = require('../utils/mappers');
const { assertStrongPassword } = require('../utils/password');
const { HttpError, badRequest, unauthorized, forbidden, conflict } = require('../utils/http-error');

const router = express.Router();
// Phản hồi chứa token không được lưu vào bộ nhớ đệm (cache) của trình duyệt / proxy.
router.use((_req, res, next) => {
  res.set('Cache-Control', 'no-store');
  next();
});
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

// Thông báo chung cho sai email HOẶC sai mật khẩu: không để lộ email nào đã có tài khoản.
const WRONG_LOGIN = 'Email hoặc mật khẩu không đúng.';

// Băm sẵn một mật khẩu giả để khi email không tồn tại vẫn tốn thời gian so khớp như bình thường
// (tránh đoán email có tồn tại hay không dựa vào thời gian phản hồi).
let dummyHash;
const getDummyHash = () => (dummyHash ??= bcrypt.hashSync('BookHub-dummy-password', config.bcryptRounds));

// Mỗi địa chỉ IP gọi đăng nhập / đăng ký tối đa 20 lần mỗi 5 phút.
const authLimiter = rateLimit({
  windowMs: 5 * 60 * 1000,
  max: 20,
  message: 'Bạn thao tác quá nhanh, vui lòng thử lại sau ít phút.',
});

const resetRequestLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  max: 5,
  message: 'Bạn đã gửi quá nhiều yêu cầu. Vui lòng thử lại sau ít phút.',
});
const resetAudience = 'bookhub-password-reset';
const invalidReset = 'Mã đặt lại mật khẩu không hợp lệ hoặc đã hết hạn.';
const resetOptions = { audience: resetAudience, algorithms: ['HS256'] };
const resetSecretIsValid = (secret) => Buffer.byteLength(secret) >= 32 && secret !== config.jwtSecret;

router.post('/forgot-password', resetRequestLimiter, async (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();
  if (!EMAIL_RE.test(email) || email.length > 100) throw badRequest('Email không hợp lệ.');
  const { key, from, secret, demoEmail } = config.passwordReset;
  if ((!demoEmail && (!key || !from)) || !resetSecretIsValid(secret)) {
    throw new HttpError(503, 'Dịch vụ đặt lại mật khẩu chưa được cấu hình.');
  }
  if (demoEmail && email !== demoEmail) {
    throw badRequest('Chế độ demo chỉ hỗ trợ email đã cấu hình.');
  }

  const result = await db.query(
    'SELECT UserId, Email, TokenVersion FROM dbo.Users WHERE Email = @email AND IsLocked = 0',
    { email },
  );
  const user = result.recordset[0];
  res.status(202).json({
    message: demoEmail
      ? 'Chế độ demo: xem mã đặt lại trong terminal backend.'
      : 'Nếu tài khoản đủ điều kiện, mã đặt lại sẽ được gửi qua email.',
  });
  if (!user) return;

  const code = jwt.sign({ v: Number(user.TokenVersion) }, secret, {
    subject: String(user.UserId),
    audience: resetAudience,
    algorithm: 'HS256',
    expiresIn: '10m',
  });
  if (demoEmail) {
    console.log(`[password-reset demo] ${user.Email}: ${code}`);
    return;
  }
  try {
    const response = await fetch('https://api.resend.com/emails', {
      method: 'POST',
      headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' },
      body: JSON.stringify({
        from,
        to: [user.Email],
        subject: 'Đặt lại mật khẩu BookHub',
        text: `Sao chép mã bên dưới vào màn hình Quên mật khẩu của BookHub. Mã có hiệu lực 10 phút.\n\n${code}\n\nNếu bạn không yêu cầu đặt lại mật khẩu, hãy bỏ qua email này.`,
      }),
      signal: AbortSignal.timeout(10000),
    });
    if (!response.ok) console.error(`[password-reset] Resend HTTP ${response.status}`);
    await response.body?.cancel();
  } catch {
    console.error('[password-reset] Không kết nối được dịch vụ gửi email.');
  }
});

router.post('/reset-password', authLimiter, async (req, res) => {
  const { secret } = config.passwordReset;
  if (!resetSecretIsValid(secret)) {
    throw new HttpError(503, 'Dịch vụ đặt lại mật khẩu chưa được cấu hình.');
  }
  const code = String(req.body?.code || '').trim();
  const password = String(req.body?.newPassword || '');
  if (!code || code.length > 1024) throw badRequest(invalidReset);

  let claims;
  try {
    claims = jwt.verify(code, secret, resetOptions);
  } catch {
    throw badRequest(invalidReset);
  }
  const id = Number(claims.sub);
  const version = claims.v;
  if (!Number.isInteger(id) || id <= 0 || !Number.isInteger(version)) throw badRequest(invalidReset);
  const result = await db.query(
    'SELECT Email FROM dbo.Users WHERE UserId = @id AND TokenVersion = @version AND IsLocked = 0',
    { id, version },
  );
  const user = result.recordset[0];
  if (!user) throw badRequest(invalidReset);
  assertStrongPassword(password, { email: user.Email });
  const hash = await bcrypt.hash(password, config.bcryptRounds);
  const updated = await db.query(
    `UPDATE dbo.Users SET PasswordHash = @hash, PasswordChangedAt = SYSDATETIME(),
       FailedLoginCount = 0, LockoutUntil = NULL, TokenVersion = TokenVersion + 1
     WHERE UserId = @id AND TokenVersion = @version AND IsLocked = 0`,
    { hash, id, version },
  );
  if (!updated.rowsAffected[0]) throw badRequest(invalidReset);
  res.json({ message: 'Đã đặt lại mật khẩu. Vui lòng đăng nhập lại.' });
});

/** POST /api/auth/register — đăng ký Reader hoặc Publisher, trả về JWT. */
router.post('/register', authLimiter, async (req, res) => {
  const fullName = String(req.body.fullName || '').trim();
  const email = String(req.body.email || '').trim().toLowerCase();
  const password = String(req.body.password || '');
  const role = String(req.body.role || 'Reader');

  if (!fullName || !email || !password) {
    throw badRequest('Vui lòng nhập đầy đủ họ tên, email và mật khẩu.');
  }
  if (fullName.length > 100) throw badRequest('Họ tên tối đa 100 ký tự.');
  if (!EMAIL_RE.test(email) || email.length > 100) throw badRequest('Email không hợp lệ.');
  assertStrongPassword(password, { email });
  if (!['Reader', 'Publisher'].includes(role)) {
    throw badRequest('Chỉ được đăng ký vai trò Reader hoặc Publisher.');
  }

  const exists = await db.query('SELECT 1 FROM dbo.Users WHERE Email = @email', { email });
  if (exists.recordset.length) {
    throw conflict('Email này đã được sử dụng.');
  }

  const hash = await bcrypt.hash(password, config.bcryptRounds);
  const result = await db.query(
    `INSERT INTO dbo.Users (FullName, Email, PasswordHash, Role, PasswordChangedAt)
     OUTPUT inserted.UserId, inserted.FullName, inserted.Email, inserted.Role, inserted.IsLocked,
            inserted.CreatedAt, inserted.TokenVersion
     VALUES (@fullName, @email, @hash, @role, SYSDATETIME())`,
    { fullName, email, hash, role },
  );
  const user = result.recordset[0];
  res.status(201).json({ token: signToken(user), user: toUser(user) });
});

/**
 * POST /api/auth/login — so khớp mật khẩu bcrypt, kiểm tra khóa, trả về JWT.
 * Nhập sai mật khẩu liên tiếp LOGIN_MAX_ATTEMPTS lần (mặc định 5) thì tạm khóa đăng nhập
 * LOGIN_LOCK_MINUTES phút (mặc định 15) để chống dò mật khẩu.
 */
router.post('/login', authLimiter, async (req, res) => {
  const email = String(req.body.email || '').trim().toLowerCase();
  const password = String(req.body.password || '');
  if (!email || !password) {
    throw badRequest('Vui lòng nhập email và mật khẩu.');
  }

  const result = await db.query(
    `SELECT UserId, FullName, Email, PasswordHash, Role, IsLocked, CreatedAt, TokenVersion,
            DATEDIFF(SECOND, SYSDATETIME(), LockoutUntil) AS LockSeconds
     FROM dbo.Users WHERE Email = @email`,
    { email },
  );
  const user = result.recordset[0];
  if (!user) {
    await bcrypt.compare(password, getDummyHash());
    throw unauthorized(WRONG_LOGIN);
  }

  const lockSeconds = Number(user.LockSeconds || 0);
  if (lockSeconds > 0) {
    throw new HttpError(
      429,
      `Bạn đã nhập sai mật khẩu quá nhiều lần. Vui lòng thử lại sau ${Math.ceil(lockSeconds / 60)} phút.`,
    );
  }

  if (!(await bcrypt.compare(password, user.PasswordHash))) {
    const max = config.loginMaxAttempts;
    const upd = await db.query(
      `UPDATE dbo.Users SET
         FailedLoginCount = CASE WHEN FailedLoginCount + 1 >= @max THEN 0 ELSE FailedLoginCount + 1 END,
         LockoutUntil     = CASE WHEN FailedLoginCount + 1 >= @max
                                 THEN DATEADD(MINUTE, @minutes, SYSDATETIME()) ELSE NULL END
       OUTPUT inserted.FailedLoginCount, CASE WHEN inserted.LockoutUntil IS NULL THEN 0 ELSE 1 END AS Locked
       WHERE UserId = @id`,
      { id: Number(user.UserId), max, minutes: config.loginLockMinutes },
    );
    const row = upd.recordset[0] || {};
    if (Number(row.Locked)) {
      throw new HttpError(
        429,
        `Bạn đã nhập sai mật khẩu ${max} lần. Đăng nhập bị tạm khóa ${config.loginLockMinutes} phút.`,
      );
    }
    const left = max - Number(row.FailedLoginCount || 0);
    throw unauthorized(left <= 2 ? `${WRONG_LOGIN} Còn ${left} lần thử trước khi bị tạm khóa.` : WRONG_LOGIN);
  }

  if (user.IsLocked) {
    throw forbidden('Tài khoản đã bị khóa. Vui lòng liên hệ quản trị viên.');
  }
  await db.query(
    `UPDATE dbo.Users SET FailedLoginCount = 0, LockoutUntil = NULL, LastLoginAt = SYSDATETIME()
     WHERE UserId = @id`,
    { id: Number(user.UserId) },
  );
  res.json({ token: signToken(user), user: toUser(user) });
});

/** GET /api/auth/me — người dùng của token hiện tại (dùng khi mở lại ứng dụng). */
router.get('/me', authenticate, (req, res) => {
  res.json(toUser(req.user));
});

module.exports = router;
