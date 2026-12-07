import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { Miniflare, convertV4MiniflareOptions } from 'miniflare';

async function fixture(t) {
  const mf = new Miniflare(convertV4MiniflareOptions({
    modules:true, scriptPath:'.wrangler/test/worker.js', compatibilityDate:'2026-10-06',
    compatibilityFlags:['nodejs_compat'], d1Databases:{ DB:'roadwise-test' },
    durableObjects:{ AUTH_RUNTIME:{ className:'AuthRuntime',useSQLite:true },SOURCE_RUNTIME:{ className:'SourceRuntime',useSQLite:true } },
    bindings:{ ALLOWED_ORIGINS:'http://localhost:19006' },
  }));
  t.after(() => mf.dispose());
  const db = await mf.getD1Database('DB');
  for(const file of ['0001_initial.sql','0002_learning.sql','0003_bank_account.sql','0004_notebooks.sql']) await db.exec((await readFile('cloudflare/migrations/'+file,'utf8')).replaceAll('\n',' '));
  const request = async (path, body, token, headers={}) => {
    const response = await mf.dispatchFetch(`https://localhost${path}`, {
      method:body === undefined ? 'GET':'POST',
      headers:{ 'Content-Type':'application/json', ...(token ? { Authorization:`Bearer ${token}` }:{}), ...headers },
      ...(body === undefined ? {} : { body:JSON.stringify(body) }),
    });
    return { status:response.status, data:await response.json() };
  };
  return { db, request, mf };
}
const account = { name:'Тестовый водитель', email:'cloud@example.test', password:'long-test-passphrase-123' };

test('Worker registration/login preserves scrypt format and only returns public user', async t => {
  const { db, request } = await fixture(t);
  const initial = await request('/v1/auth/register',{ ...account,email:' CLOUD@example.test ' });
  assert.equal(initial.status,201); assert.equal(initial.data.user.email,account.email);
  assert.deepEqual(Object.keys(initial.data.user).sort(),['email','id','name']);
  const user = await db.prepare('SELECT * FROM users').first();
  assert.equal(user.password_hash.length,128); assert.equal(user.salt.length,32);
  const session = await db.prepare('SELECT * FROM sessions').first();
  assert.notEqual(session.refresh_hash,initial.data.refreshToken);
  assert.equal((await request('/v1/auth/register',account)).status,409);
  assert.equal((await request('/v1/auth/login',{ ...account,password:'wrong' })).status,401);
  assert.equal((await request('/v1/auth/login',{ ...account,email:'unknown@example.test',password:'wrong' })).status,401);
  assert.equal((await request('/v1/auth/login',account)).status,200);
  assert.equal((await request('/v1/auth/me',undefined,initial.data.accessToken)).status,200);
  assert.equal((await request('/v1/auth/me')).status,401);
});

test('D1 refresh is atomic under concurrency and replay revokes all new credentials', async t => {
  const { request } = await fixture(t);
  const initial = (await request('/v1/auth/register',account)).data;
  const attempts = await Promise.all([0,1].map(() => request('/v1/auth/refresh',{ refreshToken:initial.refreshToken })));
  assert.deepEqual(attempts.map(entry => entry.status).sort(),[200,401]);
  const winner = attempts.find(entry => entry.status === 200).data;
  assert.equal((await request('/v1/auth/me',undefined,winner.accessToken)).status,401);
  assert.equal((await request('/v1/auth/refresh',{ refreshToken:winner.refreshToken })).status,401);
});

test('expiry, normal rotation and logout preserve absolute session lifetime', async t => {
  const { request, db } = await fixture(t);
  const initial = (await request('/v1/auth/register',account)).data;
  await db.prepare('UPDATE sessions SET access_expires=0').run();
  assert.equal((await request('/v1/auth/me',undefined,initial.accessToken)).status,401);
  const next = await request('/v1/auth/refresh',{ refreshToken:initial.refreshToken });
  assert.equal(next.status,200); assert.equal(next.data.refreshExpiresAt,initial.refreshExpiresAt);
  assert.equal((await request('/v1/auth/logout',{},next.data.accessToken)).status,200);
  assert.equal((await request('/v1/auth/me',undefined,next.data.accessToken)).status,401);
  assert.equal((await request('/v1/auth/refresh',{ refreshToken:next.data.refreshToken })).status,401);
  const login = (await request('/v1/auth/login',account)).data;
  await db.prepare('UPDATE sessions SET expires=0').run();
  assert.equal((await request('/v1/auth/refresh',{ refreshToken:login.refreshToken })).status,401);
});

test('validation, bounded JSON, durable limits, CORS and source freshness fail closed', async t => {
  const { request, db, mf } = await fixture(t);
  assert.equal((await mf.dispatchFetch('http://localhost/v1/auth/login',{ method:'POST',headers:{'Content-Type':'application/json'},body:'{}' })).status,400);
  assert.equal((await request('/v1/admin/sync',{})).status,405);
  assert.equal((await request('/v1/admin/sync')).status,404);
  assert.equal((await request('/v1/auth/register',{ ...account,password:'short' })).status,400);
  assert.equal((await request('/v1/auth/register',[])).status,400);
  assert.equal((await request('/v1/auth/login',{ password:'x'.repeat(9000) })).status,413);
  assert.equal((await mf.dispatchFetch('https://localhost/v1/auth/login',{ method:'POST',body:'{}' })).status,415);
  assert.equal((await request('/health',undefined,undefined,{ Origin:'https://untrusted.example' })).status,403);
  assert.equal((await request('/health',undefined,undefined,{ Origin:'http://localhost:19006' })).status,200);
  const fallback = await request('/v1/sources/DE'); assert.equal(fallback.data.stale,true);
  assert.equal(fallback.data.country,'DE');
  const payload = { ...fallback.data }; delete payload.stale; delete payload.fetchError;
  await db.prepare('INSERT INTO source_cache VALUES (?,?,?,NULL)').bind('DE',JSON.stringify(payload),Date.now()).run();
  assert.equal((await request('/v1/sources/DE')).data.stale,false);
  await db.prepare('UPDATE source_cache SET checked_at=0').run();
  assert.equal((await request('/v1/sources/DE')).data.stale,true);
  for (let index=0;index<10;index++) assert.equal((await request('/v1/auth/login',{ email:'limited@example.test',password:'wrong' })).status,401);
  assert.equal((await request('/v1/auth/login',{ email:'limited@example.test',password:'wrong' })).status,429);
});

test('learning sync is account scoped, authenticated, immutable and idempotent',async t=>{
 const {request,db}=await fixture(t);
 const a=(await request('/v1/auth/register',{...account,email:'learn-a@example.test'})).data;
 const b=(await request('/v1/auth/register',{...account,email:'learn-b@example.test'})).data;
 const now=Date.now();const attempt={id:'learning-test-00001',version:'2026-10-06.1',kind:'lesson',lessonId:'de-right',completedAt:now,day:new Date(now).toISOString().slice(0,10),answers:[{id:'right-first',correct:false},{id:'right-route',correct:true}]};
 assert.equal((await request('/v1/learning/progress')).status,401);
 assert.equal((await request('/v1/learning/progress',undefined,'forged')).status,401);
 assert.equal((await request('/v1/learning/progress',{events:[attempt]},a.accessToken)).status,200);
 assert.equal((await request('/v1/learning/progress',{events:[attempt]},a.accessToken)).data.events.length,1);
 const overwrite={...attempt,answers:attempt.answers.map(q=>({...q,correct:true}))};
 assert.deepEqual((await request('/v1/learning/progress',{events:[overwrite]},a.accessToken)).data.events,[attempt]);
 assert.deepEqual((await request('/v1/learning/progress',undefined,b.accessToken)).data.events,[]);
 assert.equal((await request('/v1/learning/progress',{events:[{...attempt,lessonId:'fake'}]},a.accessToken)).status,400);
 assert.equal((await request('/v1/learning/progress',{events:[attempt,attempt]},a.accessToken)).status,400);
 await db.prepare('UPDATE sessions SET access_expires=0 WHERE user_id=?').bind(a.user.id).run();
 assert.equal((await request('/v1/learning/progress',undefined,a.accessToken)).status,401);
});

test('bank history validates keys, isolates accounts, deduplicates retries and rejects overwrite',async t=>{
 const {request,db}=await fixture(t);
 const a=(await request('/v1/auth/register',{...account,email:'bank-a@example.test'})).data;
 const b=(await request('/v1/auth/register',{...account,email:'bank-b@example.test'})).data;
 const q=JSON.parse(await readFile('src/content/authored/britain-b-authored.json','utf8')).questions[0];
 const result={id:'11111111-1111-4111-8111-111111111111',completedAt:Date.now(),original:false,answers:[{questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true}]};
 assert.equal((await request('/v1/learning/banks')).status,401);
 assert.equal((await request('/v1/learning/banks',{results:[result]},a.accessToken)).status,200);
 assert.equal((await request('/v1/learning/banks',{results:[result]},a.accessToken)).data.results.length,1);
 assert.deepEqual((await request('/v1/learning/banks',undefined,b.accessToken)).data.results,[]);
 assert.equal((await request('/v1/learning/banks',{results:[{...result,completedAt:result.completedAt+1}]},a.accessToken)).status,409);
 assert.equal((await request('/v1/learning/banks',{results:[{...result,id:'22222222-2222-4222-8222-222222222222',answers:[{...result.answers[0],correct:false}]}]},a.accessToken)).status,400);
 const unanswered={...result,id:'33333333-3333-4333-8333-333333333333',mode:'exam',totalQuestions:1,duration:60,answers:[{...result.answers[0],selected:'__unanswered',correct:false}]};
 assert.equal((await request('/v1/learning/banks',{results:[unanswered]},a.accessToken)).status,200);
 assert.equal((await db.prepare('SELECT count(*) n FROM bank_attempts WHERE user_id=?').bind(a.user.id).first()).n,2);
});

test('account reset token is one-use, expires and revokes all sessions; delivery disabled uniformly',async t=>{
 const {request,db}=await fixture(t);
 const a=(await request('/v1/auth/register',{...account,email:'reset@example.test'})).data;
 const {createHash}=await import('node:crypto');
 const token='A'.repeat(43),hash=createHash('sha256').update(token).digest('hex');
 assert.equal((await request('/v1/account/reset-request',{email:'reset@example.test'})).status,503);
 assert.equal((await request('/v1/account/reset-request',{email:'absent@example.test'})).status,503);
 await db.prepare('INSERT INTO account_tokens VALUES (?,?,?,?)').bind(hash,a.user.id,'reset',Date.now()+60000).run();
 assert.equal((await request('/v1/account/reset',{token,password:'short'})).status,400);
 const attempts=await Promise.all([0,1].map(()=>request('/v1/account/reset',{token,password:'new-local-test-password'})));
 assert.deepEqual(attempts.map(r=>r.status).sort(),[200,400]);
 assert.equal((await request('/v1/auth/me',undefined,a.accessToken)).status,401);
 assert.equal((await request('/v1/auth/refresh',{refreshToken:a.refreshToken})).status,401);
 assert.equal((await request('/v1/auth/login',{email:'reset@example.test',password:'new-local-test-password'})).status,200);
 assert.equal((await request('/v1/account/reset',{token,password:'other-local-test-password'})).status,400);
});

test('verification binds the account; deletion requires password and removes only that user',async t=>{
 const {request,db}=await fixture(t);
 const a=(await request('/v1/auth/register',{...account,email:'delete-a@example.test'})).data;
 const b=(await request('/v1/auth/register',{...account,email:'delete-b@example.test'})).data;
 const {createHash}=await import('node:crypto');const token='B'.repeat(43),hash=createHash('sha256').update(token).digest('hex');
 await db.prepare('INSERT INTO account_tokens VALUES (?,?,?,?)').bind(hash,a.user.id,'verify',Date.now()+60000).run();
 assert.equal((await request('/v1/account/verify',{token},b.accessToken)).status,400);
 assert.equal((await request('/v1/account/verify',{token},a.accessToken)).status,200);
 assert.equal((await request('/v1/account/verify',{token},a.accessToken)).status,400);
 assert.equal((await request('/v1/account/status',undefined,a.accessToken)).data.verified,true);
 assert.equal((await request('/v1/account/delete',{password:'wrong'},a.accessToken)).status,401);
 assert.equal((await request('/v1/account/delete',{password:account.password},a.accessToken)).status,200);
 assert.equal((await request('/v1/auth/me',undefined,a.accessToken)).status,401);
 assert.equal((await request('/v1/auth/me',undefined,b.accessToken)).status,200);
 for(const table of ['users','sessions','learning_events','bank_attempts','account_status','account_tokens']) {
  const key=table==='users'?'id':'user_id';assert.equal((await db.prepare(`SELECT count(*) n FROM ${table} WHERE ${key}=?`).bind(a.user.id).first()).n,0);
 }
});

test('bank pages stay bounded and cursors recover every immutable attempt',async t=>{
 const {request,db}=await fixture(t);const a=(await request('/v1/auth/register',{...account,email:'pages@example.test'})).data;
 const q=JSON.parse(await readFile('src/content/authored/britain-b-authored.json','utf8')).questions[0];
 await db.batch(Array.from({length:101},(_,i)=>{
  const id=`00000000-0000-4000-8000-${String(i).padStart(12,'0')}`;
  const value={id,completedAt:Date.now(),original:false,answers:[{questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true}]};
  return db.prepare('INSERT INTO bank_attempts VALUES (?,?,?)').bind(a.user.id,id,JSON.stringify(value));
 }));
 const first=(await request('/v1/learning/banks',undefined,a.accessToken)).data;
 assert.equal(first.results.length,100);assert.ok(first.next);
 const last=(await request('/v1/learning/banks?after='+encodeURIComponent(first.next),undefined,a.accessToken)).data;
 assert.equal(last.results.length,1);assert.equal(last.next,null);
 assert.equal(new Set([...first.results,...last.results].map(r=>r.id)).size,101);
 assert.equal((await request('/v1/learning/banks?after=bad',undefined,a.accessToken)).status,400);
});


test('notebook isolates accounts and countries, CAS rejects stale and concurrent overwrites, deletion purges',async t=>{
 const {request,db}=await fixture(t);
 const a=(await request('/v1/auth/register',account)).data;
 const b=(await request('/v1/auth/register',{...account,email:'other@example.test'})).data;
 const path='/v1/learning/notebook?country=DE';
 const notebook={notes:[],skills:{},favorites:['DE-stop'],appointments:[]};
 assert.equal((await request(path)).status,401);
 assert.equal((await request('/v1/learning/notebook?country=XX',undefined,a.accessToken)).status,400);
 assert.equal((await request(path,{revision:0,notebook},a.accessToken)).status,200);
 assert.equal((await request(path,{revision:0,notebook},a.accessToken)).status,409);
 assert.equal((await request(path,undefined,b.accessToken)).data.notebook,null);
 assert.equal((await request('/v1/learning/notebook?country=PL',undefined,a.accessToken)).data.notebook,null);
 const races=await Promise.all([1,2].map(()=>request(path,{revision:1,notebook},a.accessToken)));
 assert.deepEqual(races.map(x=>x.status).sort(),[200,409]);
 assert.equal((await request(path,{revision:2,notebook:{...notebook,skills:{bad:4}}},a.accessToken)).status,400);
 assert.equal((await request('/v1/account/delete',{password:account.password},a.accessToken)).status,200);
 assert.equal((await db.prepare('SELECT count(*) AS n FROM notebooks').first()).n,0);
});
