import assert from 'node:assert/strict';
import { test } from 'node:test';

import { basicAuth, bulksmsBody, readSmsReply, senderName, SMS_TEXT, smsNumber, validOtp } from './logic';

test('only Zambian mobile numbers are accepted, returned with a plus', () => {
  assert.equal(smsNumber('260977123456'), '+260977123456');
  assert.equal(smsNumber('+260 977 123 456'), '+260977123456');
  assert.equal(smsNumber('+260511234567'), '+260511234567');
  assert.equal(smsNumber('+27821234567'), null);
  assert.equal(smsNumber('26022123456'), null);
  assert.equal(smsNumber(undefined), null);
});

test('the code must be digits', () => {
  assert.equal(validOtp('123456'), '123456');
  assert.equal(validOtp('12ab56'), null);
  assert.equal(validOtp(123456), null);
});

test('the sender name is 1 to 11 letters or digits, otherwise it is left out', () => {
  assert.equal(senderName('YOUcart'), 'YOUcart');
  assert.equal(senderName(' YOUcart '), 'YOUcart');
  assert.equal(senderName('YOU cart'), null);
  assert.equal(senderName('ABCDEFGHIJKL'), null);
  assert.equal(senderName(''), null);
  assert.equal(senderName(undefined), null);
});

test('the request holds the number and the code, adds the sender only when given, and never the secret', () => {
  const withName = bulksmsBody('+260977123456', SMS_TEXT('654321'), 'YOUcart');
  assert.equal(withName.to, '+260977123456');
  assert.ok(withName.body.includes('654321') && withName.body.includes('5 minutes'));
  assert.equal((withName as { from?: string }).from, 'YOUcart');
  assert.equal('from' in bulksmsBody('+260977123456', 'x', null), false);
  assert.equal(basicAuth('id', 'secret'), `Basic ${Buffer.from('id:secret').toString('base64')}`);
});

test('accepted is ok; bad token, credit, busy and rejections are told apart and never show details', () => {
  assert.deepEqual(readSmsReply(201, [{ id: '1', status: { type: 'ACCEPTED' } }]), { ok: true });
  const bad = readSmsReply(401, { detail: 'bad credentials' });
  assert.equal(!bad.ok && bad.reason, 'credentials');
  assert.equal(!bad.ok && /token|credit|password|api/i.test(bad.text), false);
  assert.equal((readSmsReply(402, {}) as { reason: string }).reason, 'credit');
  assert.equal((readSmsReply(429, {}) as { reason: string }).reason, 'busy');
  assert.equal((readSmsReply(400, {}) as { reason: string }).reason, 'rejected');
  assert.equal((readSmsReply(201, [{ status: { type: 'FAILED' } }]) as { reason: string }).reason, 'rejected');
  assert.equal((readSmsReply(201, 'oops') as { reason: string }).reason, 'unreadable');
  assert.equal((readSmsReply(201, []) as { reason: string }).reason, 'unreadable');
});
