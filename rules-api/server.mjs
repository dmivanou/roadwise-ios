import { createServer } from 'node:http';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { countries, fetchCountry } from './providers.mjs';
import { createAuthService } from '../auth-api/service.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const port = Number(process.env.ROADWISE_RULES_PORT ?? 8787);
const host = process.env.ROADWISE_RULES_HOST ?? '127.0.0.1';
const maxAgeMs = 6 * 60 * 60 * 1000;
const cache = new Map();
const auth = createAuthService(
  process.env.ROADWISE_AUTH_DATABASE ?? resolve(root, '.data/auth.sqlite'),
);
const allowedOrigins = (
  process.env.ROADWISE_ALLOWED_ORIGINS ??
  'http://localhost:19006,http://localhost:8081,http://127.0.0.1:19006,http://127.0.0.1:8081'
).split(',');
const bundled = JSON.parse(
  await readFile(resolve(root, 'src/content/source-snapshots.json'), 'utf8'),
);

async function sourceFor(code) {
  const saved = cache.get(code);
  if (saved && Date.now() - saved.checkedAt < maxAgeMs) return saved.result;
  try {
    const source = await fetchCountry(code);
    const result = { ...source, stale: false, fetchError: null };
    cache.set(code, { checkedAt: Date.now(), result });
    return result;
  } catch (error) {
    const fallback = saved?.result ?? bundled.find((entry) => entry.country === code);
    if (!fallback) throw error;
    return { ...fallback, stale: true, fetchError: String(error) };
  }
}

const server = createServer(async (request, response) => {
  const origin = request.headers.origin;
  if (origin && allowedOrigins.includes(origin)) {
    response.setHeader('Access-Control-Allow-Origin', origin);
    response.setHeader('Vary', 'Origin');
  }
  response.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  response.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  response.setHeader('Content-Type', 'application/json; charset=utf-8');
  response.setHeader('Cache-Control', 'no-store');
  response.setHeader('X-Content-Type-Options', 'nosniff');
  try {
    const path = new URL(request.url ?? '/', `http://${host}:${port}`).pathname;
    if (origin && !allowedOrigins.includes(origin)) {
      response.writeHead(403);
      response.end(JSON.stringify({ error: 'Origin not allowed' }));
      return;
    }
    if (request.method === 'OPTIONS') {
      response.writeHead(204);
      response.end();
      return;
    }
    if (await auth.handle(request, response, path)) return;
    if (request.method !== 'GET') {
      response.writeHead(405);
      response.end(JSON.stringify({ error: 'Method not allowed' }));
      return;
    }
    if (path === '/health') {
      response.end(
        JSON.stringify({ ok: true, countries: countries.map((country) => country.code) }),
      );
      return;
    }
    if (path === '/v1/countries') {
      response.end(JSON.stringify({ countries }));
      return;
    }
    const match = /^\/v1\/sources\/(DE|KZ|PL|GB)$/.exec(path);
    if (!match) {
      response.writeHead(404);
      response.end(JSON.stringify({ error: 'Not found' }));
      return;
    }
    response.end(JSON.stringify(await sourceFor(match[1])));
  } catch (error) {
    response.writeHead(502);
    response.end(JSON.stringify({ error: 'Official source unavailable', detail: String(error) }));
  }
});

server.listen(port, host, () =>
  console.log(`Roadwise API (rules + accounts): http://${host}:${port}`),
);
function stop() {
  server.close(() => {
    auth.close();
    process.exit(0);
  });
}
process.once('SIGINT', stop);
process.once('SIGTERM', stop);
