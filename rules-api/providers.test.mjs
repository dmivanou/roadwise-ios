import assert from 'node:assert/strict';
import test from 'node:test';
import { parseKazakhstan, parsePoland } from './providers.mjs';

test('Kazakhstan source rejects an old edition before it can feed lessons', () => {
  assert.throws(() => parseKazakhstan({ ngr: 'V2300033003', actualVersion: false, content: [] }), /unexpected document or revision/);
});

test('Poland source exposes amendments as review work, not approved lesson text', () => {
  const source = parsePoland({
    address: 'WDU19970980602',
    inForce: true,
    changeDate: '2026-09-04T00:00:00',
    status: 'akt posiada tekst jednolity',
    references: {
      'Inf. o tekście jednolitym': [{ id: 'DU/2024/1251' }, { id: 'DU/2022/988' }],
      'Akty zmieniające': [{ id: 'DU/2026/1000' }],
    },
  });
  assert.equal(source.country, 'PL');
  assert.equal(source.contentReady, false);
  assert.equal(source.sections.length, 0);
  assert.match(source.latestConsolidationUrl, /2024\/1251/);
});

test('Adilet fallback accepts only the current Russian document and bounds point 103 to chapter 13', async () => {
  const { parseKazakhstanAdilet } = await import('./parsers.mjs');
  const document = { group_number:'V2300033003',is_actual:true,is_stub:false,language:'rus',text_content:'<p>103. unrelated rule</p><h2>Глава 13. Проезд перекрестков</h2><p>103. Уступает транспортным средствам, приближающимся справа.</p><p>На таких перекрестках трамвай имеет преимущество.</p><p>104. Следующий пункт.</p><h2>Глава 14. Следующая глава</h2>' };
  const source = parseKazakhstanAdilet({ document });
  assert.equal(source.country,'KZ'); assert.equal(source.sourceUpdatedAt,null);
  assert.match(source.sections[0].text,/приближающимся справа/);
  assert.doesNotMatch(source.sections[0].text,/unrelated|104\./);
  for (const change of [{is_actual:false},{is_stub:true},{language:'kaz'},{group_number:'other'}]) assert.throws(() => parseKazakhstanAdilet({document:{...document,...change}}),/unexpected document/);
  assert.throws(() => parseKazakhstanAdilet({document:{...document,text_content:'<h2>Глава 13. Проезд перекрестков</h2><p>103. wrong</p><h2>Глава 14. Следующая глава</h2>'}}),/validation failed/);
});

test('Kazakhstan keeps the final paragraph when chapter 13 ends the document',()=>{
 const s=parseKazakhstan({ngr:'V2300033003',actualVersion:true,versionDate:'2026-01-01',index:[{title:'Глава 13. Проезд перекрестков',docIndex:0}],content:[{type:'chapter'},{type:'point',index:'103'},{type:'text',text:'Уступить приближающимся справа'},{type:'text',text:'Последний абзац'}]});
 assert.match(s.sections[0].text,/Последний абзац$/);
});
test('Poland resolves multiple consolidations in one year by publication position',()=>{
 const s=parsePoland({address:'WDU19970980602',inForce:true,changeDate:'2026-01-01',references:{'Inf. o tekście jednolitym':[{id:'DU/2025/100'},{id:'DU/2025/900'},{id:'DU/2024/1500'}]}});
 assert.match(s.latestConsolidationUrl,/2025\/900/);
});
