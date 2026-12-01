import assert from 'node:assert/strict';
import { test } from 'node:test';

import { formatLocalNumber, maskPhone, normalizeZambianNumber, parseOtp, phoneForSave, resendWait } from './phone';

test('Zambian numbers are turned into +260 form', () => {
  for (const input of ['0977123456', '977123456', '260977123456', '+260 977 123 456', '097-712-3456', '00260977123456']) {
    assert.deepEqual(normalizeZambianNumber(input), { phone: '+260977123456' }, input);
  }
  assert.deepEqual(normalizeZambianNumber('0966 000 111'), { phone: '+260966000111' });
});

test('wrong numbers get a plain explanation', () => {
  assert.ok('error' in normalizeZambianNumber(''));
  assert.ok('error' in normalizeZambianNumber('09771234'));
  assert.ok('error' in normalizeZambianNumber('0211123456'));
  assert.ok('error' in normalizeZambianNumber('abc'));
  assert.ok('error' in normalizeZambianNumber('+44 7911 123456'));
});

test('the number is hidden in the middle', () => {
  assert.equal(maskPhone('+260977123456'), '+26097***456');
});

test('the code must be digits', () => {
  assert.deepEqual(parseOtp('123 456'), { code: '123456' });
  assert.ok('error' in parseOtp('12345'));
  assert.ok('error' in parseOtp('12a456'));
});

test('resend waits 60 seconds', () => {
  assert.equal(resendWait(1000, 1000), 60);
  assert.equal(resendWait(1000, 31000), 30);
  assert.equal(resendWait(1000, 90000), 0);
});

test('numbers are shown the way people write them', () => {
  assert.equal(formatLocalNumber('+260977123456'), '0977 123 456');
  assert.equal(formatLocalNumber('not a number'), 'not a number');
});

test('the profile phone box: empty removes, good numbers are cleaned, bad ones explain', () => {
  assert.deepEqual(phoneForSave(''), { phone: null });
  assert.deepEqual(phoneForSave('   '), { phone: null });
  assert.deepEqual(phoneForSave('0977 123 456'), { phone: '+260977123456' });
  assert.ok('error' in phoneForSave('12345'));
  assert.deepEqual(phoneForSave('0551234567'), { phone: '+260551234567' });
  assert.ok('error' in phoneForSave('0477123456'));
});

test('numbers starting 05 (+2605…) are accepted and shown like the others', () => {
  for (const input of ['0551234567', '551234567', '260551234567', '+260 55 123 4567', '055-123-4567']) {
    assert.deepEqual(normalizeZambianNumber(input), { phone: '+260551234567' }, input);
  }
  assert.equal(formatLocalNumber('+260551234567'), '0551 234 567');
  assert.ok('error' in normalizeZambianNumber('0451234567'));
});
