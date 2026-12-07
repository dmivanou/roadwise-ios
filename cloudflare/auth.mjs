import { randomBytes, randomUUID, createHash, scrypt as scryptCallback, timingSafeEqual } from 'node:crypto';
import { promisify } from 'node:util';
const scrypt = promisify(scryptCallback);
const PASSWORD_OPTIONS = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };
const ACCESS_TTL = 15 * 60 * 1000;
const SESSION_TTL = 30 * 24 * 60 * 60 * 1000;
const hash = (value) => createHash('sha256').update(value).digest('hex');
const publicUser = ({ id, name, email }) => ({ id, name, email });
export class ApiError extends Error {
  constructor(status, code, message) { super(message); this.status = status; this.code = code; }
}
const expired = () => new ApiError(401, 'session_expired', 'Сессия завершена. Войдите ещё раз.');
const invalid = () => new ApiError(401, 'invalid_credentials', 'Проверьте почту и пароль.');
export async function readBody(request, maxBytes = 8192) {
  if (!request.headers.get('content-type')?.startsWith('application/json')) throw new ApiError(415, 'invalid_body', 'Ожидается JSON.');
  const reader = request.body?.getReader();
  let total = 0; const chunks = [];
  if (reader) {
    try {
      while (true) {
        const { done, value } = await reader.read(); if (done) break;
        total += value.byteLength;
        if (total > maxBytes) throw new ApiError(413, 'invalid_body', 'Запрос слишком большой.');
        chunks.push(value);
      }
    } finally { await reader.cancel(); reader.releaseLock(); }
  }
  const bytes = new Uint8Array(total); let offset = 0;
  for (const chunk of chunks) { bytes.set(chunk, offset); offset += chunk.byteLength; }
  try {
    const body = JSON.parse(new TextDecoder().decode(bytes));
    if (!body || typeof body !== 'object' || Array.isArray(body)) throw new Error();
    return body;
  } catch { throw new ApiError(400, 'invalid_body', 'Не удалось прочитать запрос.'); }
}
export function createCloudAuth(db, { now = Date.now } = {}) {
  const stmt = (sql, ...args) => db.prepare(sql).bind(...args);
  async function limit(key, max) {
    const time = now();
    const row = await stmt(`INSERT INTO auth_limits VALUES (?,1,?) ON CONFLICT(key) DO UPDATE SET
      count=CASE WHEN until<=? THEN 1 ELSE count+1 END,
      until=CASE WHEN until<=? THEN excluded.until ELSE until END RETURNING count`, hash(key), time+15*60*1000, time, time).first();
    if (row.count > max) throw new ApiError(429, 'rate_limited', 'Слишком много попыток. Попробуйте через 15 минут.');
  }
  function tokens() {
    const accessToken = randomBytes(32).toString('base64url');
    const refreshToken = randomBytes(48).toString('base64url');
    return { accessToken, refreshToken, accessExpiresAt: now()+ACCESS_TTL };
  }
  async function issue(user) {
    const pair = tokens(); const expires = now()+SESSION_TTL;
    await stmt('INSERT INTO sessions VALUES (?,?,?,?,?,?)', randomUUID(), user.id, hash(pair.accessToken), hash(pair.refreshToken), pair.accessExpiresAt, expires).run();
    return { user: publicUser(user), ...pair, refreshExpiresAt: expires };
  }
  async function register(body) {
    const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
    const name = typeof body.name === 'string' ? body.name.trim() : '';
    if (name.length < 2 || name.length > 60) throw new ApiError(400, 'invalid_name', 'Введите имя от 2 до 60 символов.');
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new ApiError(400, 'invalid_email', 'Проверьте адрес электронной почты.');
    if (typeof body.password !== 'string' || body.password.length < 10 || body.password.length > 128) throw new ApiError(400, 'invalid_password', 'Пароль должен содержать от 10 до 128 символов.');
    const salt = randomBytes(16).toString('hex');
    const passwordHash = (await scrypt(body.password, salt, 64, PASSWORD_OPTIONS)).toString('hex');
    const user = { id: randomUUID(), email, name };
    try { await stmt('INSERT INTO users VALUES (?,?,?,?,?,?)', user.id, email, name, salt, passwordHash, now()).run(); }
    catch (error) {
      if (error.message?.includes('UNIQUE constraint failed: users.email')) throw new ApiError(409, 'email_taken', 'Этот адрес уже используется. Войдите в свой аккаунт.');
      throw error;
    }
    return issue(user);
  }
  async function login(body) {
    const email = typeof body.email === 'string' ? body.email.trim().toLowerCase() : '';
    if (email.length > 254 || typeof body.password !== 'string' || body.password.length > 128) throw invalid();
    await limit(`email:${email}`, 10);
    const user = await stmt('SELECT * FROM users WHERE email=?', email).first();
    // Exactly one full-cost derivation for known and unknown accounts, no startup hash.
    const actual = await scrypt(body.password, user?.salt ?? '00000000000000000000000000000000', 64, PASSWORD_OPTIONS);
    const expected = user ? Buffer.from(user.password_hash, 'hex') : Buffer.alloc(64);
    if (!timingSafeEqual(actual, expected) || !user) throw invalid();
    // Keep the shared counter: a concurrent successful login must not erase failures.
    return issue(user);
  }
  async function refresh(body) {
    if (typeof body.refreshToken !== 'string' || !/^[A-Za-z0-9_-]{64}$/.test(body.refreshToken)) throw expired();
    const fingerprint = hash(body.refreshToken); const pair = tokens(); const time = now();
    // All three statements run in one D1 transaction. CAS prevents two concurrent
    // requests from issuing credentials; a replay deletes the entire session family.
    const results = await db.batch([
      stmt('DELETE FROM sessions WHERE id IN (SELECT session_id FROM used_refresh WHERE hash=?)', fingerprint),
      stmt('INSERT INTO used_refresh SELECT ?,id FROM sessions WHERE refresh_hash=? AND expires>?', fingerprint, fingerprint, time),
      stmt('UPDATE sessions SET access_hash=?,refresh_hash=?,access_expires=? WHERE refresh_hash=? AND expires>? RETURNING user_id,expires', hash(pair.accessToken), hash(pair.refreshToken), pair.accessExpiresAt, fingerprint, time),
    ]);
    const row = results[2].results[0]; if (!row) throw expired();
    const user = await stmt('SELECT * FROM users WHERE id=?', row.user_id).first();
    return { user: publicUser(user), ...pair, refreshExpiresAt: row.expires };
  }
  async function sessionFor(request) {
    const token = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(request.headers.get('authorization') ?? '')?.[1];
    const session = token && await stmt('SELECT * FROM sessions WHERE access_hash=? AND access_expires>? AND expires>?', hash(token), now(), now()).first();
    if (!session) throw expired(); return session;
  }
  return {
    sessionFor, limit,
    async handle(request, path) {
      const ip = request.headers.get('CF-Connecting-IP') ?? 'local-test';
      await limit(`ip:${ip}`, 60);
      if (request.method === 'POST' && path === '/v1/auth/register') { await limit(`register:${ip}`, 10); return { status:201, data: await register(await readBody(request)) }; }
      if (request.method === 'POST' && path === '/v1/auth/login') return { data: await login(await readBody(request)) };
      if (request.method === 'POST' && path === '/v1/auth/refresh') return { data: await refresh(await readBody(request)) };
      if (request.method === 'GET' && path === '/v1/auth/me') {
        const session = await sessionFor(request);
        return { data: { user: publicUser(await stmt('SELECT * FROM users WHERE id=?', session.user_id).first()) } };
      }
      if (request.method === 'POST' && path === '/v1/auth/logout') {
        const session = await sessionFor(request); await stmt('DELETE FROM sessions WHERE id=?', session.id).run(); return { data: { ok:true } };
      }
      throw new ApiError(404, 'not_found', 'Маршрут не найден.');
    },
  };
}
