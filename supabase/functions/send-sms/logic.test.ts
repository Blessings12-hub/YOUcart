import assert from 'node:assert/strict';
import { test } from 'node:test';

import { ontechBody, ontechNumber, readOntechReply, SMS_TEXT, targetPhone, validOtp } from './logic';

test('only Zambian mobile numbers are accepted, as digits starting with 260', () => {
  assert.equal(ontechNumber('260977123456'), '260977123456');
  assert.equal(ontechNumber('+260 977 123 456'), '260977123456');
  assert.equal(ontechNumber('+260511234567'), '260511234567');
  assert.equal(ontechNumber('+27821234567'), null);
  assert.equal(ontechNumber('26022123456'), null);
  assert.equal(ontechNumber(undefined), null);
});

test('the number comes from new_phone when someone adds or changes it, and from phone for phone sign-in', () => {
  assert.equal(targetPhone({ phone: '', new_phone: '260766722880' }), '260766722880');
  assert.equal(targetPhone({ new_phone: '260766722880' }), '260766722880');
  assert.equal(targetPhone({ phone: '260977123456' }), '260977123456');
  // A pending change wins over the old number the account already has.
  assert.equal(targetPhone({ phone: '260977123456', new_phone: '260766722880' }), '260766722880');
  assert.equal(targetPhone({ phone: '', new_phone: '' }), null);
  assert.equal(targetPhone({ new_phone: '+27821234567' }), null);
  assert.equal(targetPhone(undefined), null);
});

test('the code must be digits', () => {
  assert.equal(validOtp('123456'), '123456');
  assert.equal(validOtp('12ab56'), null);
  assert.equal(validOtp(123456), null);
});

test('the request follows the Ontech JSON API shape and the text holds the code, not the key', () => {
  const body = ontechBody('KEY', 'YOUcart', '260977123456', SMS_TEXT('654321'));
  assert.deepEqual(body.auth, { api_key: 'KEY', sender_id: 'YOUcart' });
  assert.equal(body.messages.length, 1);
  assert.equal(body.messages[0]?.phone, '260977123456');
  assert.ok(body.messages[0]?.message.includes('654321'));
  assert.ok(body.messages[0]?.message.includes('5 minutes'));
});

test('only status 100 counts as sent; credit and key problems are named but never shown in detail', () => {
  assert.deepEqual(readOntechReply(true, { status: 100, message: 'Success' }), { ok: true });
  const credit = readOntechReply(true, { status: 101 });
  assert.equal(credit.ok, false);
  assert.equal(!credit.ok && credit.reason, 'credit');
  const key = readOntechReply(true, { status: 102 });
  assert.equal(!key.ok && key.reason, 'credentials');
  assert.equal(!key.ok && /api|key|credit/i.test(key.text), false);
  const other = readOntechReply(true, { status: 103 });
  assert.equal(!other.ok && other.reason, 'rejected');
  assert.equal(readOntechReply(false, { status: 100 }).ok, false);
  const junk = readOntechReply(true, 'oops');
  assert.equal(!junk.ok && junk.reason, 'unreadable');
});
