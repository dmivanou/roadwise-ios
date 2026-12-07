import { readBoundedBody } from './read-bounded-body.mjs';
import { execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { GERMANY_URL, BRITAIN_URL, KAZAKHSTAN_URL, POLAND_URL } from './catalog.mjs';
import { parseGermany, parseBritain, parseKazakhstan, parsePoland } from './parsers.mjs';
export { countries } from './catalog.mjs';
export { parseGermany, parseBritain, parseKazakhstan, parsePoland } from './parsers.mjs';
const TIMEOUT_MS = 15000;
const execFileAsync = promisify(execFile);

async function getResponse(url, maxBytes) {
  const response = await fetch(url, { signal: AbortSignal.timeout(TIMEOUT_MS), headers: { 'user-agent': 'Roadwise source monitor/0.1 (educational prototype)' } });
  if (!response.ok) throw new Error(`Source returned HTTP ${response.status}: ${url}`);
  const bytes = await readBoundedBody(response, maxBytes);
  if (bytes.byteLength > maxBytes) throw new Error(`Source exceeds ${maxBytes} bytes: ${url}`);
  return { bytes, lastModified: response.headers.get('last-modified') };
}

async function getResponseWithSystemTrust(url, maxBytes) {
  // law.gov.kz uses Kazakhstan's national CA; macOS curl can verify it through
  // the OS trust store while Node's bundled CA set cannot.
  const { stdout } = await execFileAsync('curl', ['--fail', '--location', '--silent', '--show-error', '--max-time', '15', url], {
    encoding: 'buffer',
    maxBuffer: maxBytes + 1024,
  });
  const bytes = new Uint8Array(stdout);
  if (bytes.byteLength > maxBytes) throw new Error(`Source exceeds ${maxBytes} bytes: ${url}`);
  return { bytes };
}

export async function fetchCountry(code) {
  if (code === 'DE') {
    const { bytes, lastModified } = await getResponse(GERMANY_URL, 2_000_000);
    return parseGermany(bytes, new Date().toISOString(), lastModified);
  }
  if (code === 'GB') {
    const { bytes } = await getResponse(BRITAIN_URL, 2_000_000);
    return parseBritain(JSON.parse(Buffer.from(bytes).toString('utf8')));
  }
  if (code === 'KZ') {
    const { bytes } = await getResponseWithSystemTrust(KAZAKHSTAN_URL, 8_000_000);
    return parseKazakhstan(JSON.parse(Buffer.from(bytes).toString('utf8')));
  }
  if (code === 'PL') {
    const { bytes } = await getResponse(POLAND_URL, 2_000_000);
    return parsePoland(JSON.parse(Buffer.from(bytes).toString('utf8')));
  }
  throw new Error(`Unsupported country: ${code}`);
}
