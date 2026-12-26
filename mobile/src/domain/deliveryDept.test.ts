import assert from 'node:assert/strict';
import { test } from 'node:test';

import { cleanCode, codeMessage, codeReady, driverActions, failReasonsFor, jobStatusLabel, num, rows } from './deliveryDept';

test('codes keep only six digits', () => {
  assert.equal(cleanCode('12 34-56'), '123456');
  assert.equal(cleanCode('1234567'), '123456');
  assert.equal(codeReady('12345'), false);
  assert.equal(codeReady('123 456'), true);
});
test('code messages', () => {
  assert.equal(codeMessage({ ok: true }), 'Code accepted.');
  assert.equal(codeMessage({ ok: false, reason: 'That code is not right.', triesLeft: 1 }), 'That code is not right. 1 try left.');
  assert.equal(codeMessage({ ok: false, reason: 'Ask for a new code.' }), 'Ask for a new code.');
});
test('the driver only sees the buttons that fit the step', () => {
  assert.deepEqual(driverActions('offered'), ['accept', 'reject']);
  assert.ok(driverActions('accepted').includes('collect'));
  assert.ok(driverActions('in_transit').includes('deliver'));
  assert.deepEqual(driverActions('delivered'), []);
});
test('failure reasons fit the step', () => {
  assert.deepEqual(failReasonsFor('accepted').map((r) => r.key), ['seller_unavailable', 'other']);
  assert.ok(!failReasonsFor('in_transit').map((r) => r.key).includes('seller_unavailable'));
});
test('labels and safe parsing', () => {
  assert.equal(jobStatusLabel('in_transit'), 'On the way to you');
  assert.equal(jobStatusLabel('weird'), 'weird');
  assert.equal(num('x'), 0);
  assert.deepEqual(rows(null), []);
});

import { toSwitchRows } from './switches';
test('the three delivery department switches are shown on the switches screen', () => {
  const rows = toSwitchRows([
    { key: 'delivery.department.enabled', on: false, label: 'a', needs: '' },
    { key: 'delivery.pricing.enabled', on: false, label: 'b', needs: '' },
    { key: 'delivery.settlement.enabled', on: false, label: 'c', needs: '' },
  ]);
  assert.equal(rows.length, 3);
});
