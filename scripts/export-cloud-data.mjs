// One-time, operator-only export. Output contains hashes/salts and session hashes:
// keep it outside Git, transfer only to the dedicated Roadwise D1, then remove.
import { DatabaseSync } from 'node:sqlite';
import { writeFileSync, chmodSync } from 'node:fs';
const [database, output] = process.argv.slice(2);
if (!database || !output) throw new Error('Usage: node scripts/export-cloud-data.mjs DATABASE OUTPUT.sql');
const db = new DatabaseSync(database, { readOnly:true });
const quote = value => typeof value === 'number' ? String(value) : "'"+String(value).replaceAll("'","''")+"'";
const statements = []; const counts = {};
db.exec('BEGIN');
try {
  for (const table of ['users','sessions','used_refresh']) {
    const rows = db.prepare(`SELECT * FROM ${table}`).all(); counts[table]=rows.length;
    for (const row of rows) statements.push(`INSERT INTO ${table} (${Object.keys(row).join(',')}) VALUES (${Object.values(row).map(quote).join(',')});`);
  }
  db.exec('COMMIT');
} finally { db.close(); }
writeFileSync(output,statements.join('\n')+'\n',{ mode:0o600,flag:'wx' }); chmodSync(output,0o600);
console.log('Export counts only:',counts);
