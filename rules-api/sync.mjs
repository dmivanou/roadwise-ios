import { writeFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { countries, fetchCountry } from './providers.mjs';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const results = await Promise.all(countries.map(async ({ code }) => {
  const source = await fetchCountry(code);
  console.log(`${code}: ${source.title} · ${source.fingerprint.slice(0, 12)} · ${source.retrievedAt}`);
  return source;
}));

await writeFile(resolve(root, 'src/content/source-snapshots.json'), JSON.stringify(results, null, 2) + '\n');
console.log('Wrote src/content/source-snapshots.json');
