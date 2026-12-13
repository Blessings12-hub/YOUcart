import assert from 'node:assert/strict';
import { test } from 'node:test';

import { formatEntry, speedEntries, speedMark, speedPathOf } from './speedLog';

test('addresses are logged without search words or ids', () => {
  assert.equal(speedPathOf('https://x.supabase.co/rest/v1/rpc/search_listings?q=secret'), '/rest/v1/rpc/search_listings');
  assert.equal(speedPathOf('https://x.supabase.co/rest/v1/orders/123e4567-e89b-12d3-a456-426614174000'), '/rest/v1/orders/:id');
});

test('the diary keeps only the latest entries and reads clearly', () => {
  for (let i = 0; i < 100; i += 1) speedMark(`step ${i}`, 1500, 'HTTP 200');
  assert.equal(speedEntries().length, 80);
  assert.match(formatEntry({ at: 2500, label: 'GET /a', ms: 1500, note: 'HTTP 200' }), /^2\.5s {2}GET \/a took 1\.5s {2}\(HTTP 200\)$/);
});
