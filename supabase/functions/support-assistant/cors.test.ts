import assert from 'node:assert/strict';
import { test } from 'node:test';

import { corsHeaders } from './cors';

test('the live and test sites are allowed, and the origin is echoed back', () => {
  assert.equal(corsHeaders('https://youcart-mobile.vercel.app', undefined)['Access-Control-Allow-Origin'], 'https://youcart-mobile.vercel.app');
  assert.equal(corsHeaders('https://youcart-test.vercel.app', undefined)['Access-Control-Allow-Origin'], 'https://youcart-test.vercel.app');
});

test('other sites get no permission header, and never a wildcard', () => {
  const h = corsHeaders('https://evil.example', undefined);
  assert.equal(h['Access-Control-Allow-Origin'], undefined);
  assert.equal(corsHeaders(null, undefined)['Access-Control-Allow-Origin'], undefined);
  assert.ok(!Object.values(corsHeaders('https://evil.example', undefined)).includes('*'));
});

test('extra sites can be added by the owner', () => {
  assert.equal(corsHeaders('https://shop.example.zm', ' https://shop.example.zm ,')['Access-Control-Allow-Origin'], 'https://shop.example.zm');
});
