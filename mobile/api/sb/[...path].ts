// A relay to YOUcart's own Supabase project, for phones on networks that cannot reach supabase.co directly.
// The app only uses it when a direct connection fails (see src/lib/routedFetch.ts). It forwards to the project named in
// EXPO_PUBLIC_SUPABASE_URL for this deployment (LIVE or TEST), and only to the public API paths below.
export const config = { runtime: 'edge' };

const ALLOWED = ['/auth/v1/', '/rest/v1/', '/storage/v1/', '/functions/v1/'];
const DROP_REQUEST = new Set(['host', 'connection', 'content-length', 'cookie', 'origin', 'referer', 'x-forwarded-for', 'x-forwarded-host', 'x-forwarded-proto', 'x-real-ip']);
const DROP_RESPONSE = new Set(['content-encoding', 'content-length', 'transfer-encoding', 'connection']);

export default async function handler(req: Request): Promise<Response> {
  const base = process.env.EXPO_PUBLIC_SUPABASE_URL;
  if (!base) return new Response('Not set up', { status: 503 });

  const incoming = new URL(req.url);
  const rest = incoming.pathname.replace(/^\/api\/sb/, '');
  if (!ALLOWED.some((p) => rest.startsWith(p)) || rest.includes('..')) return new Response('Not found', { status: 404 });

  const upstream = new URL(rest + incoming.search, base);
  const headers = new Headers();
  req.headers.forEach((value, key) => {
    const k = key.toLowerCase();
    if (!DROP_REQUEST.has(k) && !k.startsWith('x-vercel-')) headers.set(key, value);
  });

  const hasBody = req.method !== 'GET' && req.method !== 'HEAD';
  const init: RequestInit & { duplex?: 'half' } = { method: req.method, headers, redirect: 'manual' };
  if (hasBody) { init.body = req.body; init.duplex = 'half'; }

  let res: Response;
  try {
    res = await fetch(upstream, init);
  } catch {
    return new Response('Could not reach the database', { status: 502 });
  }
  const out = new Headers();
  res.headers.forEach((value, key) => { if (!DROP_RESPONSE.has(key.toLowerCase())) out.set(key, value); });
  return new Response(res.body, { status: res.status, statusText: res.statusText, headers: out });
}
