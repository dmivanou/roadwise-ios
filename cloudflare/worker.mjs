import { notebookRequest } from './notebook.mjs';
import { accountRequest } from './account.mjs';
import { bankRequest } from './banks.mjs';
import { learningRequest } from './learning.mjs';
import { createCloudAuth, ApiError } from './auth.mjs';
import { countries } from '../rules-api/catalog.mjs';
import { sourceFor, updateSource } from './sources.mjs';
import { DurableObject, WorkerEntrypoint } from 'cloudflare:workers';
export default {
  async fetch(request, env) {
    const origin = request.headers.get('origin');
    const origins = (env.ALLOWED_ORIGINS ?? '').split(',');
    const headers = { 'Content-Type':'application/json; charset=utf-8', 'Cache-Control':'no-store', 'X-Content-Type-Options':'nosniff' };
    if (origin && origins.includes(origin)) Object.assign(headers, { 'Access-Control-Allow-Origin':origin, Vary:'Origin', 'Access-Control-Allow-Headers':'Content-Type, Authorization', 'Access-Control-Allow-Methods':'GET, POST, OPTIONS' });
    const json = (data, status=200) => new Response(JSON.stringify(data), { status, headers });
    if (origin && !origins.includes(origin)) return json({ error:'Origin not allowed' },403);
    if (request.method === 'OPTIONS') return new Response(null, { status:204, headers });
    try {
      const path = new URL(request.url).pathname;
      if (path.startsWith('/v1/auth/') || path.startsWith('/v1/account/') || (path === '/v1/learning/progress' || path === '/v1/learning/banks' || path === '/v1/learning/notebook')) {
        if (new URL(request.url).protocol !== 'https:') return json({ code:'https_required', error:'Для входа нужен защищённый HTTPS-сервис.' },400);
        const result = await env.AUTH_RUNTIME.getByName('auth-v1').fetch(request);
        return new Response(result.body, { status:result.status, headers });
      }
      if (request.method !== 'GET') return json({ error:'Method not allowed' },405);
      if (path === '/health') return json({ ok:true, countries:countries.map(country => country.code), hosting:'cloudflare' });
      if (path === '/v1/countries') return json({ countries });
      const code = /^\/v1\/sources\/(DE|KZ|PL|GB)$/.exec(path)?.[1];
      if (code) return json(await sourceFor(env.DB, code));
      return json({ error:'Not found' },404);
    } catch (error) {
      if (error instanceof ApiError) return json({ code:error.code, error:error.message },error.status);
      // Only a generic event goes to logs. No request body, password, token or D1 error.
      console.error('Roadwise API operation failed');
      return json({ code:'server_error', error:'Не удалось выполнить запрос. Попробуйте позже.' },500);
    }
  },
  async scheduled(_event, env, ctx) { ctx.waitUntil(runSourceSync(env)); },
};

// Internal bindings only: these objects have no public URL or administrative route.
// SQLite-backed namespaces are available on Free; account data remains in D1.
export class AuthRuntime extends DurableObject {
  async fetch(request) {
    try {
      const path=new URL(request.url).pathname;
      const auth=createCloudAuth(this.env.DB);
      const result=path==='/v1/learning/notebook' ? await notebookRequest(request,this.env.DB,auth) : path.startsWith('/v1/account/') ? await accountRequest(request,this.env.DB,auth,this.env,this.ctx) : path==='/v1/learning/banks' ? await bankRequest(request,this.env.DB,auth) : path==='/v1/learning/progress' ? await learningRequest(request,this.env.DB,auth) : await auth.handle(request,path);
      return Response.json(result.data, { status:result.status ?? 200 });
    } catch (error) {
      if (error instanceof ApiError) return Response.json({ code:error.code,error:error.message },{ status:error.status });
      console.error('Roadwise account operation failed');
      return Response.json({ code:'server_error',error:'Не удалось выполнить запрос. Попробуйте позже.' },{ status:500 });
    }
  }
}
export class SourceRuntime extends DurableObject {
  async update(code) {
    if (!countries.some(country => country.code === code)) throw new Error('Unsupported country');
    const result = await updateSource(this.env.DB,code);
    return { country:code,stale:result.stale,retrievedAt:result.retrievedAt };
  }
}

async function runSourceSync(env) {
  const results = [];
  for (const { code } of countries) results.push(await env.SOURCE_RUNTIME.getByName(code).update(code));
  await env.DB.batch([env.DB.prepare('DELETE FROM sessions WHERE expires<=?').bind(Date.now()),env.DB.prepare('DELETE FROM auth_limits WHERE until<=?').bind(Date.now())]);
  return results;
}
// Operator RPC, accessible through an authenticated same-account service binding.
// It is never routed from the public HTTP API.
export class SourceAdmin extends WorkerEntrypoint {
  async sync() { return runSourceSync(this.env); }
}
