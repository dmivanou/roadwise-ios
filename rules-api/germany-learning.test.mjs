import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';import {zipSync,strToU8} from 'fflate';import {parseGermany} from './parsers.mjs';
import refs from '../src/content/germany-reviewed-sources.json' with {type:'json'};
// Extracted from official StVO XML checked 2026-10-06. Only referenced norms/rows remain.
const xml=readFileSync(new URL('./fixtures/de-stvo-sample.xml',import.meta.url),'utf8');const archive=s=>zipSync({'stvo.xml':strToU8(s)});
test('German extractor preserves all seven reviewed clauses and their individual fingerprints',()=>{
 const source=parseGermany(archive(xml));assert.equal(source.sections.length,7);
 for(const ref of refs)assert.equal(source.sections.find(s=>s.id===ref.id)?.fingerprint,ref.fingerprint,ref.id);
});
test('missing normative STOP or turning requirements fail closed',()=>{
 for(const phrase of ['muss anhalten und Vorfahrt gewähren','entgegenkommende Fahrzeuge durchfahren lassen','muss hier anhalten'])assert.throws(()=>parseGermany(archive(xml.replace(phrase,'unbekannt'))));
});
