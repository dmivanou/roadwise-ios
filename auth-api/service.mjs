import {
  randomBytes,
  randomUUID,
  createHash,
  scrypt as scryptCallback,
  timingSafeEqual,
} from 'node:crypto';
import { promisify } from 'node:util';
import { DatabaseSync } from 'node:sqlite';
import { mkdirSync, chmodSync } from 'node:fs';
import { dirname } from 'node:path';

const scrypt = promisify(scryptCallback);
const ACCESS_TTL = 15 * 60 * 1000;
const SESSION_TTL = 30 * 24 * 60 * 60 * 1000;
const hash = (value) => createHash('sha256').update(value).digest('hex');
const emailOf = (value) => (typeof value === 'string' ? value.trim().toLowerCase() : '');
const publicUser = (row) => ({ id: row.id, name: row.name, email: row.email });
const options = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };

export class AuthError extends Error {
  constructor(status, code, message) {
    super(message);
    this.status = status;
    this.code = code;
  }
}

export function createAuthService(databasePath, { now = Date.now } = {}) {
  if (databasePath !== ':memory:')
    mkdirSync(dirname(databasePath), { recursive: true, mode: 0o700 });
  const db = new DatabaseSync(databasePath);
  if (databasePath !== ':memory:') chmodSync(databasePath, 0o600);
  db.exec(`PRAGMA foreign_keys=ON;
    CREATE TABLE IF NOT EXISTS users (id TEXT PRIMARY KEY, email TEXT UNIQUE NOT NULL, name TEXT NOT NULL,
      salt TEXT NOT NULL, password_hash TEXT NOT NULL, created_at INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, user_id TEXT NOT NULL REFERENCES users(id),
      access_hash TEXT UNIQUE NOT NULL, refresh_hash TEXT UNIQUE NOT NULL,
      access_expires INTEGER NOT NULL, expires INTEGER NOT NULL);
    CREATE TABLE IF NOT EXISTS used_refresh (hash TEXT PRIMARY KEY, session_id TEXT NOT NULL REFERENCES sessions(id) ON DELETE CASCADE);
  `);
  const attempts = new Map();
  const dummySalt = randomBytes(16).toString('hex');
  const dummyHash = scrypt('dummy-password-for-timing', dummySalt, 64, options);

  function limit(key, max, window = 15 * 60 * 1000) {
    const time = now();
    for (const [id, entry] of attempts) if (entry.until <= time) attempts.delete(id);
    const entry = attempts.get(key) ?? { count: 0, until: time + window };
    entry.count++;
    attempts.set(key, entry);
    if (entry.count > max)
      throw new AuthError(429, 'rate_limited', 'Слишком много попыток. Попробуйте через 15 минут.');
  }
  function cleanup() {
    db.prepare('DELETE FROM sessions WHERE expires <= ?').run(now());
  }
  function issue(user, sessionId, expires = now() + SESSION_TTL) {
    const accessToken = randomBytes(32).toString('base64url');
    const refreshToken = randomBytes(48).toString('base64url');
    const accessExpiresAt = now() + ACCESS_TTL;
    if (sessionId) {
      db.prepare(
        'UPDATE sessions SET access_hash=?, refresh_hash=?, access_expires=? WHERE id=?',
      ).run(hash(accessToken), hash(refreshToken), accessExpiresAt, sessionId);
    } else {
      db.prepare('INSERT INTO sessions VALUES (?, ?, ?, ?, ?, ?)').run(
        randomUUID(),
        user.id,
        hash(accessToken),
        hash(refreshToken),
        accessExpiresAt,
        expires,
      );
    }
    return {
      user: publicUser(user),
      accessToken,
      refreshToken,
      accessExpiresAt,
      refreshExpiresAt: expires,
    };
  }
  async function register(body) {
    const email = emailOf(body.email);
    const name = typeof body.name === 'string' ? body.name.trim() : '';
    if (name.length < 2 || name.length > 60)
      throw new AuthError(400, 'invalid_name', 'Введите имя от 2 до 60 символов.');
    if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))
      throw new AuthError(400, 'invalid_email', 'Проверьте адрес электронной почты.');
    if (
      typeof body.password !== 'string' ||
      body.password.length < 10 ||
      body.password.length > 128
    )
      throw new AuthError(
        400,
        'invalid_password',
        'Пароль должен содержать от 10 до 128 символов.',
      );
    const salt = randomBytes(16).toString('hex');
    const passwordHash = (await scrypt(body.password, salt, 64, options)).toString('hex');
    const user = { id: randomUUID(), email, name };
    try {
      db.prepare('INSERT INTO users VALUES (?, ?, ?, ?, ?, ?)').run(
        user.id,
        email,
        name,
        salt,
        passwordHash,
        now(),
      );
    } catch (error) {
      if (error.code === 'ERR_SQLITE_ERROR' && error.message.includes('UNIQUE'))
        throw new AuthError(
          409,
          'email_taken',
          'Этот адрес уже используется. Войдите в свой аккаунт.',
        );
      throw error;
    }
    return issue(user);
  }
  async function login(body) {
    const email = emailOf(body.email);
    if (email.length > 254 || typeof body.password !== 'string' || body.password.length > 128)
      throw new AuthError(401, 'invalid_credentials', 'Проверьте почту и пароль.');
    limit(`email:${hash(email)}`, 10);
    const user = db.prepare('SELECT * FROM users WHERE email=?').get(email);
    const actual = await scrypt(body.password, user?.salt ?? dummySalt, 64, options);
    const expected = user ? Buffer.from(user.password_hash, 'hex') : await dummyHash;
    if (!timingSafeEqual(actual, expected) || !user)
      throw new AuthError(401, 'invalid_credentials', 'Проверьте почту и пароль.');
    // A successful concurrent login must not erase the shared failure counter.
    return issue(user);
  }
  function refresh(body) {
    if (typeof body.refreshToken !== 'string' || body.refreshToken.length > 256)
      throw new AuthError(401, 'session_expired', 'Войдите в аккаунт ещё раз.');
    const fingerprint = hash(body.refreshToken);
    const session = db
      .prepare('SELECT * FROM sessions WHERE refresh_hash=? AND expires>?')
      .get(fingerprint, now());
    if (!session) {
      const reused = db
        .prepare('SELECT session_id FROM used_refresh WHERE hash=?')
        .get(fingerprint);
      if (reused) db.prepare('DELETE FROM sessions WHERE id=?').run(reused.session_id);
      throw new AuthError(401, 'session_expired', 'Сессия завершена. Войдите ещё раз.');
    }
    const user = db.prepare('SELECT * FROM users WHERE id=?').get(session.user_id);
    db.exec('BEGIN');
    try {
      db.prepare('INSERT INTO used_refresh VALUES (?, ?)').run(fingerprint, session.id);
      const next = issue(user, session.id, session.expires);
      db.exec('COMMIT');
      return next;
    } catch (error) {
      db.exec('ROLLBACK');
      throw error;
    }
  }
  function sessionFor(request) {
    const token = /^Bearer ([A-Za-z0-9_-]{43})$/.exec(request.headers.authorization ?? '')?.[1];
    const session =
      token &&
      db
        .prepare('SELECT * FROM sessions WHERE access_hash=? AND access_expires>? AND expires>?')
        .get(hash(token), now(), now());
    if (!session) throw new AuthError(401, 'session_expired', 'Сессия завершена. Войдите ещё раз.');
    return session;
  }
  async function readBody(request) {
    if (!request.headers['content-type']?.startsWith('application/json'))
      throw new AuthError(415, 'invalid_body', 'Ожидается JSON.');
    let bytes = 0;
    const chunks = [];
    for await (const chunk of request) {
      bytes += chunk.length;
      if (bytes > 8192) throw new AuthError(413, 'invalid_body', 'Запрос слишком большой.');
      chunks.push(chunk);
    }
    try {
      const body = JSON.parse(Buffer.concat(chunks).toString('utf8'));
      if (!body || typeof body !== 'object' || Array.isArray(body)) throw new Error();
      return body;
    } catch {
      throw new AuthError(400, 'invalid_body', 'Не удалось прочитать запрос.');
    }
  }

  return {
    close: () => db.close(),
    async handle(request, response, path) {
      if (!path.startsWith('/v1/auth/')) return false;
      try {
        cleanup();
        limit(`ip:${request.socket.remoteAddress}`, 60);
        let data;
        if (request.method === 'POST' && path === '/v1/auth/register') {
          limit(`register:${request.socket.remoteAddress}`, 10);
          data = await register(await readBody(request));
          response.statusCode = 201;
        } else if (request.method === 'POST' && path === '/v1/auth/login')
          data = await login(await readBody(request));
        else if (request.method === 'POST' && path === '/v1/auth/refresh')
          data = refresh(await readBody(request));
        else if (request.method === 'GET' && path === '/v1/auth/me') {
          const session = sessionFor(request);
          data = {
            user: publicUser(db.prepare('SELECT * FROM users WHERE id=?').get(session.user_id)),
          };
        } else if (request.method === 'POST' && path === '/v1/auth/logout') {
          const session = sessionFor(request);
          db.prepare('DELETE FROM sessions WHERE id=?').run(session.id);
          data = { ok: true };
        } else throw new AuthError(404, 'not_found', 'Маршрут не найден.');
        response.end(JSON.stringify(data));
      } catch (error) {
        response.statusCode = error instanceof AuthError ? error.status : 500;
        response.end(
          JSON.stringify({
            code: error.code ?? 'server_error',
            error:
              error instanceof AuthError
                ? error.message
                : 'Не удалось выполнить запрос. Попробуйте позже.',
          }),
        );
      }
      return true;
    },
  };
}
