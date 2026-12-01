import assert from 'node:assert/strict';
import test from 'node:test';

import { idLabel, idShareText, isMemberCode, parseMemberIds } from './memberId';

test('only real-looking ID numbers are accepted', () => {
  assert.equal(isMemberCode('USR-000123'), true);
  assert.equal(isMemberCode('BIZ-1234567'), true);
  assert.equal(isMemberCode('usr-000123'), false);
  assert.equal(isMemberCode('USR-123'), false);
  assert.equal(isMemberCode('ABC-000123'), false);
});

test('rows are cleaned and put in a steady order', () => {
  const rows = [
    { kind: 'business', code: 'BIZ-000002', name: 'Sam Beds' },
    { kind: 'user', code: 'USR-000010', name: null },
    { kind: 'seller', code: 'SLR-000004', name: null },
    { kind: 'user', code: 'nonsense', name: null },
    { kind: 'robot', code: 'USR-000011', name: null },
    null,
  ];
  assert.deepEqual(parseMemberIds(rows).map((r) => r.code), ['USR-000010', 'SLR-000004', 'BIZ-000002']);
  assert.deepEqual(parseMemberIds(undefined), []);
});

test('labels and share text', () => {
  assert.equal(idLabel({ kind: 'user', code: 'USR-000010', name: null }), 'Account ID');
  assert.equal(idLabel({ kind: 'business', code: 'BIZ-000002', name: 'Sam Beds' }), 'Business ID · Sam Beds');
  assert.equal(idShareText({ kind: 'seller', code: 'SLR-000004', name: null }), 'Seller ID: SLR-000004');
});
