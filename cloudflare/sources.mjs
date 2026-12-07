import { readBoundedBody } from '../rules-api/read-bounded-body.mjs';
import { countries, GERMANY_URL, BRITAIN_URL, POLAND_URL } from '../rules-api/catalog.mjs';
import { parseGermany, parseBritain, parsePoland, parseKazakhstanAdilet } from '../rules-api/parsers.mjs';
import bundled from '../src/content/source-snapshots.json' with { type: 'json' };
const MAX_AGE = 6*60*60*1000;
const definitions = {
  DE: [GERMANY_URL, 2_000_000, (bytes, modified) => parseGermany(bytes, new Date().toISOString(), modified)],
  GB: [BRITAIN_URL, 2_000_000, bytes => parseBritain(JSON.parse(new TextDecoder().decode(bytes)))],
  KZ: ['https://adilet.zan.kz/api/documents/by-ngr/V2300033003?language=rus', 8_000_000, bytes => parseKazakhstanAdilet(JSON.parse(new TextDecoder().decode(bytes)))],
  PL: [POLAND_URL, 2_000_000, bytes => parsePoland(JSON.parse(new TextDecoder().decode(bytes)))],
};
export async function updateSource(db, code) {
  const [url, maximum, parse] = definitions[code];
  try {
    const response = await fetch(url, { signal: AbortSignal.timeout(15000), headers: { 'user-agent':'Roadwise source monitor/0.2 (educational prototype)' } });
    if (!response.ok) throw new Error(`Source returned HTTP ${response.status}`);
    const bytes = await readBoundedBody(response, maximum);
    const result = parse(bytes, response.headers.get('last-modified'));
    await db.prepare(`INSERT INTO source_cache VALUES (?,?,?,NULL) ON CONFLICT(country) DO UPDATE SET payload=excluded.payload,checked_at=excluded.checked_at,error=NULL`).bind(code, JSON.stringify(result), Date.now()).run();
    return { ...result, stale:false, fetchError:null };
  } catch (error) {
    console.warn("Official source check failed", code, error.message);
    // Retain last verified data; never turn a failed check into a fresh timestamp.
    await db.prepare('UPDATE source_cache SET error=? WHERE country=?').bind('Не удалось проверить официальный источник.', code).run();
    return sourceFor(db, code);
  }
}
export async function sourceFor(db, code) {
  const row = await db.prepare('SELECT * FROM source_cache WHERE country=?').bind(code).first();
  const result = row ? JSON.parse(row.payload) : bundled.find(entry => entry.country === code);
  const stale = !row || !!row.error || Date.now()-row.checked_at > MAX_AGE;
  return { ...result, stale, fetchError: stale ? row?.error ?? 'Проверка актуальности ожидается.' : null };
}
