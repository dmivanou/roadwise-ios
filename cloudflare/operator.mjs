// Run only via wrangler dev --ip 127.0.0.1 with operator.jsonc.
// Existing Wrangler OAuth authorizes the remote service binding.
export default {
  async fetch(request,env) {
    if(request.method !== 'POST' || new URL(request.url).pathname !== '/sync') return new Response('Not found',{status:404});
    return Response.json(await env.ROADWISE_SOURCES.sync());
  },
};
