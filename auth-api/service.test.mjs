import test from 'node:test';
import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { createAuthService } from './service.mjs';

async function fixture(t, options = {}) {
  const folder = mkdtempSync(join(tmpdir(), 'roadwise-auth-'));
  const database = join(folder, 'auth.sqlite');
  const service = createAuthService(database, options);
  const server = createServer(async (req, res) => {
    res.setHeader('Content-Type', 'application/json');
    await service.handle(req, res, new URL(req.url, 'http://localhost').pathname);
  });
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  t.after(async () => {
    await new Promise((resolve) => server.close(resolve));
    service.close();
    rmSync(folder, { recursive: true, force: true });
  });
  async function request(path, body, token) {
    const response = await fetch(`http://127.0.0.1:${server.address().port}/v1/auth/${path}`, {
      method: body === undefined ? 'GET' : 'POST',
      headers: {
        'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      ...(body === undefined ? {} : { body: JSON.stringify(body) }),
    });
    return { status: response.status, data: await response.json() };
  }
  return { request, database };
}
const account = {
  name: 'Тестовый водитель',
  email: 'driver@example.test',
  password: 'long-test-passphrase-123',
};

test('register persists hashed credentials, normalizes email and rejects duplicates', async (t) => {
  const { request, database } = await fixture(t);
  const result = await request('register', { ...account, email: ' DRIVER@example.test ' });
  assert.equal(result.status, 201);
  assert.equal(result.data.user.email, account.email);
  assert.equal((await request('me', undefined, result.data.accessToken)).status, 200);
  const db = new DatabaseSync(database);
  const row = db.prepare('SELECT * FROM users').get();
  const saved = db.prepare('SELECT * FROM sessions').get();
  assert.notEqual(row.password_hash, account.password);
  assert.equal(row.password_hash.length, 128);
  assert.equal(row.salt.length, 32);
  assert.notEqual(saved.refresh_hash, result.data.refreshToken);
  db.close();
  assert.equal((await request('register', account)).status, 409);
  assert.equal(
    (await request('login', { email: account.email, password: account.password })).status,
    200,
  );
  const reopened = createAuthService(database);
  reopened.close();
});

test('wrong credentials and missing/forged tokens cannot access an account', async (t) => {
  const { request } = await fixture(t);
  await request('register', account);
  const wrong = await request('login', { email: account.email, password: 'wrong' });
  const unknown = await request('login', { email: 'unknown@example.test', password: 'wrong' });
  assert.equal(wrong.status, 401);
  assert.deepEqual(wrong.data, unknown.data);
  assert.equal((await request('me')).status, 401);
  assert.equal((await request('me', undefined, 'f'.repeat(43))).status, 401);
});

test('refresh rotates credentials; replay revokes the session family', async (t) => {
  const { request } = await fixture(t);
  const initial = (await request('register', account)).data;
  const rotated = await request('refresh', { refreshToken: initial.refreshToken });
  assert.equal(rotated.status, 200);
  assert.notEqual(rotated.data.refreshToken, initial.refreshToken);
  assert.equal((await request('me', undefined, initial.accessToken)).status, 401);
  assert.equal((await request('me', undefined, rotated.data.accessToken)).status, 200);
  assert.equal((await request('refresh', { refreshToken: initial.refreshToken })).status, 401);
  assert.equal((await request('me', undefined, rotated.data.accessToken)).status, 401);
  assert.equal((await request('refresh', { refreshToken: rotated.data.refreshToken })).status, 401);
});

test('logout invalidates both access and refresh tokens', async (t) => {
  const { request } = await fixture(t);
  const session = (await request('register', account)).data;
  assert.equal((await request('logout', {}, session.accessToken)).status, 200);
  assert.equal((await request('me', undefined, session.accessToken)).status, 401);
  assert.equal((await request('refresh', { refreshToken: session.refreshToken })).status, 401);
});

test('access expires after 15 minutes and refresh expires after 30 days', async (t) => {
  let time = 1_000_000;
  const { request } = await fixture(t, { now: () => time });
  const session = (await request('register', account)).data;
  time += 16 * 60 * 1000;
  assert.equal((await request('me', undefined, session.accessToken)).status, 401);
  const rotated = await request('refresh', { refreshToken: session.refreshToken });
  assert.equal(rotated.status, 200);
  assert.equal(rotated.data.refreshExpiresAt, session.refreshExpiresAt);
  time = session.refreshExpiresAt + 1;
  assert.equal((await request('refresh', { refreshToken: rotated.data.refreshToken })).status, 401);
});

test('validation, body limits and rate limiting reject invalid requests', async (t) => {
  const { request } = await fixture(t);
  assert.equal((await request('register', { ...account, password: 'short' })).status, 400);
  assert.equal((await request('register', { ...account, email: 'broken' })).status, 400);
  assert.equal((await request('login', { password: 'a'.repeat(9000) })).status, 413);
  assert.equal((await request('register', [])).status, 400);
  for (let index = 0; index < 10; index++)
    assert.equal((await request('login', { email: account.email, password: 'wrong' })).status, 401);
  assert.equal((await request('login', { email: account.email, password: 'wrong' })).status, 429);
});

test('successful login preserves the account attempt budget, matching the cloud service',async t=>{
 const {request}=await fixture(t);await request('register',account);
 for(let i=0;i<9;i++)assert.equal((await request('login',{email:account.email,password:'wrong'})).status,401);
 assert.equal((await request('login',account)).status,200);
 assert.equal((await request('login',{email:account.email,password:'wrong'})).status,429);
});
