import {randomBytes,createHash,scrypt as callback,timingSafeEqual} from 'node:crypto';
import {promisify} from 'node:util';
import {ApiError,readBody} from './auth.mjs';
const scrypt=promisify(callback),options={N:32768,r:8,p:1,maxmem:64*1024*1024};
const hash=s=>createHash('sha256').update(s).digest('hex');
const invalid=()=>new ApiError(400,'invalid_account_token','Ссылка недействительна или истекла. Запросите новую.');
export async function accountRequest(request,db,auth,env,ctx){
 const path=new URL(request.url).pathname,ip=request.headers.get('CF-Connecting-IP')??'local-test';
 await auth.limit('account-ip:'+ip,30);const stmt=(sql,...args)=>db.prepare(sql).bind(...args);
 if(request.method==='GET'&&path==='/v1/account/status'){
  const s=await auth.sessionFor(request),row=await stmt('SELECT verified_at FROM account_status WHERE user_id=?',s.user_id).first();
  return {data:{verified:!!row?.verified_at,emailDelivery:!!(env.RESEND_API_KEY&&env.MAIL_FROM)}};
 }
 if(request.method!=='POST')throw new ApiError(405,'method_not_allowed','Метод не поддерживается.');
 const body=await readBody(request);
 if(path==='/v1/account/delete'){
  const s=await auth.sessionFor(request);await auth.limit('account-delete:'+s.user_id,5);
  const user=await stmt('SELECT * FROM users WHERE id=?',s.user_id).first();
  if(!user||typeof body.password!=='string'||body.password.length>128||!timingSafeEqual(await scrypt(body.password,user.salt,64,options),Buffer.from(user.password_hash,'hex')))throw new ApiError(401,'invalid_credentials','Проверьте пароль.');
  await db.batch([stmt('DELETE FROM used_refresh WHERE session_id IN (SELECT id FROM sessions WHERE user_id=?)',s.user_id),...['sessions','learning_events','bank_attempts','account_tokens','account_status','notebooks'].map(t=>stmt(`DELETE FROM ${t} WHERE user_id=?`,s.user_id)),stmt('DELETE FROM users WHERE id=?',s.user_id)]);
  return {data:{ok:true}};
 }
 if(path==='/v1/account/reset-request'||path==='/v1/account/verify-request'){
  if(!env.RESEND_API_KEY||!env.MAIL_FROM)throw new ApiError(503,'mail_unavailable','Отправка писем пока не подключена.');
  const verify=path.endsWith('verify-request');let user;
  if(verify){const s=await auth.sessionFor(request);user=await stmt('SELECT * FROM users WHERE id=?',s.user_id).first();}
  else{const email=typeof body.email==='string'?body.email.trim().toLowerCase():'';if(email.length>254||!/^\S+@\S+\.\S+$/.test(email))throw new ApiError(400,'invalid_email','Проверьте адрес электронной почты.');await auth.limit('reset-email:'+email,3);user=await stmt('SELECT * FROM users WHERE email=?',email).first();}
  if(user){
   await auth.limit('mail-user:'+user.id,3);const token=randomBytes(32).toString('base64url'),kind=verify?'verify':'reset';
   await db.batch([stmt('DELETE FROM account_tokens WHERE user_id=? AND kind=?',user.id,kind),stmt('INSERT INTO account_tokens VALUES (?,?,?,?)',hash(token),user.id,kind,Date.now()+1800000)]);
   const deliver=async()=>{ const sent=await fetch('https://api.resend.com/emails',{method:'POST',headers:{Authorization:`Bearer ${env.RESEND_API_KEY}`,'Content-Type':'application/json','Idempotency-Key':hash(token)},body:JSON.stringify({from:env.MAIL_FROM,to:[user.email],subject:`RoadWit.: ${verify?'confirm email':'reset password'}`,text:`Open RoadWit.:\nroadwise://account/${kind}?token=${token}\n\nCode: ${token}\nValid for 30 minutes. If you did not request this, ignore this message.`})});
   if(!sent.ok){await stmt('DELETE FROM account_tokens WHERE hash=?',hash(token)).run();console.error('Roadwise mail delivery failed');} };
   if(ctx)ctx.waitUntil(deliver().catch(()=>console.error('Roadwise mail delivery failed')));else await deliver();
  }
  return {status:202,data:{ok:true}};
 }
 if(path==='/v1/account/verify'||path==='/v1/account/reset'){
  const verify=path.endsWith('/verify'),kind=verify?'verify':'reset';
  if(typeof body.token!=='string'||!/^[A-Za-z0-9_-]{43}$/.test(body.token))throw invalid();
  const fingerprint=hash(body.token),now=Date.now(),token=await stmt('SELECT * FROM account_tokens WHERE hash=? AND kind=? AND expires>?',fingerprint,kind,now).first();if(!token)throw invalid();
  if(verify){const s=await auth.sessionFor(request);if(s.user_id!==token.user_id)throw invalid();const result=await db.batch([stmt('INSERT INTO account_status SELECT user_id,? FROM account_tokens WHERE hash=? AND kind=? AND expires>? ON CONFLICT(user_id) DO UPDATE SET verified_at=excluded.verified_at',now,fingerprint,kind,now),stmt('DELETE FROM account_tokens WHERE hash=? AND expires>? RETURNING hash',fingerprint,now)]);if(!result[1].results.length)throw invalid();}
  else{
   if(typeof body.password!=='string'||body.password.length<10||body.password.length>128)throw new ApiError(400,'invalid_password','Пароль должен содержать от 10 до 128 символов.');
   const salt=randomBytes(16).toString('hex'),derived=(await scrypt(body.password,salt,64,options)).toString('hex');
   const exists="EXISTS (SELECT 1 FROM account_tokens WHERE hash=? AND kind='reset' AND expires>?)";
   const result=await db.batch([stmt(`UPDATE users SET salt=?,password_hash=? WHERE id=? AND ${exists} RETURNING id`,salt,derived,token.user_id,fingerprint,now),stmt(`DELETE FROM used_refresh WHERE session_id IN (SELECT id FROM sessions WHERE user_id=?) AND ${exists}`,token.user_id,fingerprint,now),stmt(`DELETE FROM sessions WHERE user_id=? AND ${exists}`,token.user_id,fingerprint,now),stmt('DELETE FROM account_tokens WHERE user_id=? AND kind=? AND EXISTS (SELECT 1 FROM account_tokens WHERE hash=? AND expires>?)',token.user_id,kind,fingerprint,now)]);if(!result[0].results.length)throw invalid();
  }
  return {data:{ok:true}};
 }
 throw new ApiError(404,'not_found','Маршрут не найден.');
}
