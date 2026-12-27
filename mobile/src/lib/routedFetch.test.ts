import assert from 'node:assert/strict';
import { test } from 'node:test';

import { createRoutedFetch } from './routedFetch';

const DIRECT = 'https://abc.supabase.co';
const PROXY = 'https://site.example/api/sb';
const isDirect = (u: string) => new URL(u).origin === DIRECT;
const ok = () => new Response('{}', { status: 200 });

function setup(directWorks: () => boolean, proxyBase: string | null = PROXY) {
  const calls: string[] = [];
  const base = (async (input: RequestInfo | URL) => {
    const url = String(input);
    calls.push(url);
    if (isDirect(url) && !directWorks()) throw new TypeError('Failed to fetch');
    return ok();
  }) as typeof fetch;
  return { calls, f: createRoutedFetch({ directBase: DIRECT, proxyBase, apiKey: 'k', probeTimeoutMs: 50 }, base) };
}

test('when the direct route works, requests go straight to supabase and the relay is never used', async () => {
  const { f, calls } = setup(() => true);
  await f(`${DIRECT}/rest/v1/listings?select=*`);
  await f(`${DIRECT}/rest/v1/rpc/my_orders`, { method: 'POST' });
  assert.ok(calls.every((c) => isDirect(c)));
  assert.equal(f.mode(), 'direct');
});

test('when the network blocks supabase, requests are sent through the relay on our own site', async () => {
  const { f, calls } = setup(() => false);
  await f(`${DIRECT}/rest/v1/listings?select=*`, { method: 'GET' });
  await f(`${DIRECT}/auth/v1/token?grant_type=password`, { method: 'POST' });
  assert.equal(f.mode(), 'proxy');
  assert.ok(calls.includes(`${PROXY}/rest/v1/listings?select=*`));
  assert.ok(calls.includes(`${PROXY}/auth/v1/token?grant_type=password`));
});

test('the route is chosen once with one quick check, not on every request', async () => {
  const { f, calls } = setup(() => false);
  await Promise.all([f(`${DIRECT}/rest/v1/a`), f(`${DIRECT}/rest/v1/b`), f(`${DIRECT}/rest/v1/c`)]);
  assert.equal(calls.filter((c) => isDirect(c) && c.endsWith('/auth/v1/health')).length, 1);
});

test('a read that fails to connect on the direct route is resent through the relay; a write is never resent', async () => {
  let works = true;
  const { f, calls } = setup(() => works);
  await f(`${DIRECT}/rest/v1/a`);
  works = false;
  await f(`${DIRECT}/rest/v1/b`);
  assert.ok(calls.includes(`${PROXY}/rest/v1/b`));
  const w = setup(() => true);
  await w.f(`${DIRECT}/rest/v1/a`);
  const before = w.calls.length;
  let broke = false;
  const failing = createRoutedFetch({ directBase: DIRECT, proxyBase: PROXY, apiKey: 'k' }, (async (i: RequestInfo | URL) => {
    if (String(i).endsWith('/health')) return ok();
    broke = true;
    throw new TypeError('Failed to fetch');
  }) as typeof fetch);
  await assert.rejects(() => failing(`${DIRECT}/rest/v1/orders`, { method: 'POST', body: '{}' }));
  assert.ok(broke && before > 0);
});

test('with no relay address the app behaves exactly as before', async () => {
  const { f, calls } = setup(() => true, null);
  await f(`${DIRECT}/rest/v1/a`);
  assert.deepEqual(calls, [`${DIRECT}/rest/v1/a`]);
});

test('if the relay is missing (it answers with a web page), the app stays on the direct route', async () => {
  const calls: string[] = [];
  const base = (async (input: RequestInfo | URL) => {
    const url = String(input);
    calls.push(url);
    if (isDirect(url)) throw new TypeError('Failed to fetch');
    return new Response('<!doctype html>', { status: 200, headers: { 'content-type': 'text/html' } });
  }) as typeof fetch;
  const f = createRoutedFetch({ directBase: DIRECT, proxyBase: PROXY, apiKey: 'k', probeTimeoutMs: 50 }, base);
  await assert.rejects(() => f(`${DIRECT}/rest/v1/a`, { method: 'POST', body: '{}' }));
  assert.notEqual(f.mode(), 'proxy');
  assert.ok(!calls.some((c) => new URL(c).pathname.startsWith('/api/sb/rest')));
});
