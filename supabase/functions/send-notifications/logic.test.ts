import assert from 'node:assert/strict';
import { test } from 'node:test';

import { appLink, buildEmail, gmailSettings, isWebPushToken, smtpErrorIsFinal, webPushStatusIsGone } from './logic';

test('only app pages become links, never other sites', () => {
  assert.equal(appLink('https://youcart-mobile.vercel.app/', '/fees'), 'https://youcart-mobile.vercel.app/fees');
  assert.equal(appLink('https://a.app', '//evil.example'), null);
  assert.equal(appLink('https://a.app', 'https://evil.example'), null);
  assert.equal(appLink('https://a.app', null), null);
});

test('the email is built from the notification and is safe to show', () => {
  const m = buildEmail({ title: 'Fee due <b>', body: 'Pay "soon" & keep selling', link: '/fees' }, 'https://a.app');
  assert.equal(m.subject, 'Fee due <b>');
  assert.ok(m.html.includes('Fee due &lt;b&gt;'));
  assert.ok(m.html.includes('Pay &quot;soon&quot; &amp; keep selling'));
  assert.ok(m.text.includes('https://a.app/fees'));
  assert.ok(!m.html.includes('<b>'));
});

test('a title cannot add email headers and an empty title gets a name', () => {
  assert.equal(buildEmail({ title: 'Hi\r\nBcc: x@y.z', body: null, link: null }, 'https://a.app').subject, 'Hi Bcc: x@y.z');
  assert.equal(buildEmail({ title: '  ', body: null, link: null }, 'https://a.app').subject, 'YOUcart');
});

test('Gmail settings need an address and an app password', () => {
  assert.deepEqual(gmailSettings(' me@gmail.com ', 'abcd efgh ijkl mnop'), { user: 'me@gmail.com', pass: 'abcdefghijklmnop' });
  assert.equal(gmailSettings('me', 'abcdefghijklmnop'), null);
  assert.equal(gmailSettings('me@gmail.com', ''), null);
  assert.equal(gmailSettings(undefined, undefined), null);
});

test('wrong login or bad recipient is final, a busy server is retried', () => {
  assert.equal(smtpErrorIsFinal('Invalid login: 535-5.7.8 Username and Password not accepted'), true);
  assert.equal(smtpErrorIsFinal('550 mailbox unavailable'), true);
  assert.equal(smtpErrorIsFinal('Connection timeout'), false);
  assert.equal(smtpErrorIsFinal('550 5.4.5 Daily user sending quota exceeded'), false);
});

test('browser subscriptions are told apart from phone tokens', () => {
  const sub = JSON.stringify({ endpoint: 'https://fcm.googleapis.com/x', keys: { p256dh: 'p', auth: 'a' } });
  assert.equal(isWebPushToken(sub), true);
  assert.equal(isWebPushToken('ExponentPushToken[abc]'), false);
  assert.equal(isWebPushToken('{"endpoint":"http://x","keys":{"p256dh":"p","auth":"a"}}'), false);
  assert.equal(isWebPushToken('{broken'), false);
});

test('only 404 and 410 mean the browser subscription is gone', () => {
  assert.equal(webPushStatusIsGone(410), true);
  assert.equal(webPushStatusIsGone(404), true);
  assert.equal(webPushStatusIsGone(429), false);
  assert.equal(webPushStatusIsGone(undefined), false);
});
