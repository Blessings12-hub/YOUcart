// Some mobile networks cannot reach supabase.co directly (the app then never loads unless a VPN is on).
// This chooses the route once, with a quick check, and uses a relay on YOUcart's own website when the direct route fails:
//  - Direct route works: nothing changes.
//  - Direct route fails to connect: requests go through <site>/api/sb/..., which forwards them to the same database.
// The check is repeated every few minutes, and when a direct request fails to connect. A request that changes data is
// never sent twice: only the choice of route changes, never a repeat of something that may already have worked.

export type RoutedOptions = {
  directBase: string;
  proxyBase: string | null; // for example https://youcart-mobile.vercel.app/api/sb; null turns the relay off
  apiKey: string;
  probeTimeoutMs?: number;
  recheckMs?: number;
  now?: () => number;
};

type Mode = 'unknown' | 'direct' | 'proxy';

export function createRoutedFetch(opts: RoutedOptions, baseFetch: typeof fetch = (...a) => fetch(...a)): typeof fetch & { mode: () => Mode } {
  const probeMs = opts.probeTimeoutMs ?? 8000;
  const recheckMs = opts.recheckMs ?? 5 * 60 * 1000;
  const clock = opts.now ?? Date.now;
  let mode: Mode = 'unknown';
  let decidedAt = 0;
  let probing: Promise<Mode> | null = null;

  async function probe(): Promise<Mode> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), probeMs);
    try {
      await baseFetch(`${opts.directBase}/auth/v1/health`, { headers: { apikey: opts.apiKey }, signal: controller.signal });
      return 'direct';
    } catch {
      return await relayWorks() ? 'proxy' : 'direct';
    } finally {
      clearTimeout(timer);
    }
  }

  // The relay is only chosen when it really answers like the database (not a web page, not an error), so a missing
  // or broken relay can never make things worse than the direct route.
  async function relayWorks(): Promise<boolean> {
    if (!opts.proxyBase) return false;
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), probeMs);
    try {
      const res = await baseFetch(`${opts.proxyBase}/auth/v1/health`, { headers: { apikey: opts.apiKey }, signal: controller.signal });
      const type = res.headers.get('content-type') ?? '';
      return res.status < 500 && !type.includes('text/html');
    } catch {
      return false;
    } finally {
      clearTimeout(timer);
    }
  }

  async function decide(force = false): Promise<Mode> {
    if (!opts.proxyBase) return 'direct';
    if (!force && mode !== 'unknown' && !(mode === 'proxy' && clock() - decidedAt > recheckMs)) return mode;
    if (!probing) {
      probing = probe().then((m) => { mode = m; decidedAt = clock(); return m; }).finally(() => { probing = null; });
    }
    return probing;
  }

  function viaProxy(input: RequestInfo | URL): RequestInfo | URL {
    if (!opts.proxyBase) return input;
    if (typeof input === 'string') return input.startsWith(`${opts.directBase}/`) ? opts.proxyBase + input.slice(opts.directBase.length) : input;
    if (input instanceof URL) return viaProxy(input.toString()) as string;
    return input;
  }

  const routed = (async (input: RequestInfo | URL, init?: RequestInit) => {
    const m = await decide();
    if (m === 'proxy') return baseFetch(viaProxy(input), init);
    try {
      return await baseFetch(input, init);
    } catch (error) {
      // The caller gave up on purpose: leave it alone.
      if (init?.signal?.aborted) throw error;
      // Direct failed to connect. Choose the route again for the next requests; resend this one only if it is a read.
      mode = 'unknown';
      const method = (init?.method ?? 'GET').toUpperCase();
      if (!opts.proxyBase || (method !== 'GET' && method !== 'HEAD')) throw error;
      if ((await decide(true)) === 'proxy') return baseFetch(viaProxy(input), init);
      throw error;
    }
  }) as typeof fetch & { mode: () => Mode };
  routed.mode = () => mode;
  return routed;
}
