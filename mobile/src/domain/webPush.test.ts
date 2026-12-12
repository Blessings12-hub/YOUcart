import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isWebPushToken, subscriptionToToken, urlBase64ToBytes, webPushSupport } from './webPush';

test('the public key text turns into bytes', () => {
  // "AQAB" is base64 for the bytes 1, 0, 1
  assert.deepEqual(Array.from(urlBase64ToBytes('AQAB')), [1, 0, 1]);
  assert.deepEqual(Array.from(urlBase64ToBytes('_-8')), [255, 239]); // url-safe characters and missing padding
});

test('only a real browser subscription counts as a web token', () => {
  const good = JSON.stringify({ endpoint: 'https://fcm.example/abc', keys: { p256dh: 'p', auth: 'a' } });
  assert.equal(isWebPushToken(good), true);
  assert.equal(isWebPushToken('ExponentPushToken[abc]'), false);
  assert.equal(isWebPushToken('{not json'), false);
  assert.equal(isWebPushToken(JSON.stringify({ endpoint: 'http://insecure', keys: { p256dh: 'p', auth: 'a' } })), false);
  assert.equal(isWebPushToken(JSON.stringify({ endpoint: 'https://x', keys: { p256dh: 'p' } })), false);
});

test('a subscription is trimmed to what is needed', () => {
  const t = subscriptionToToken({ endpoint: 'https://fcm.example/abc', keys: { p256dh: 'p', auth: 'a' }, ...({ expirationTime: null } as object) });
  assert.equal(t, '{"endpoint":"https://fcm.example/abc","keys":{"p256dh":"p","auth":"a"}}');
  assert.equal(subscriptionToToken({ endpoint: 'https://x' }), null);
});

test('iPhone must add the app to the Home Screen first', () => {
  const base = { hasServiceWorker: true, hasPushManager: true, hasNotification: true };
  assert.equal(webPushSupport({ ...base, isIos: true, standalone: false }), 'needs-home-screen');
  assert.equal(webPushSupport({ ...base, isIos: true, standalone: true }), 'ok');
  assert.equal(webPushSupport({ ...base, isIos: false, standalone: false }), 'ok');
  assert.equal(webPushSupport({ ...base, hasPushManager: false, isIos: false, standalone: false }), 'unsupported');
});
