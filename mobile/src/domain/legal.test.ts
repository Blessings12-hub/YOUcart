import assert from 'node:assert/strict';
import test from 'node:test';

import { isLegalType, LEGAL_ORDER, parseSections, sortLegal } from './legal';

test('every legal document type has a place in the list', () => {
  assert.equal(new Set(LEGAL_ORDER).size, 9);
  assert.ok(isLegalType('terms') && isLegalType('business_agreement'));
  assert.ok(!isLegalType('nonsense') && !isLegalType(undefined));
});

test('documents are listed in the planned order and unknown ones go last', () => {
  const sorted = sortLegal([{ docType: 'delivery' }, { docType: 'zzz' }, { docType: 'terms' }, { docType: 'privacy' }]);
  assert.deepEqual(sorted.map((d) => d.docType), ['terms', 'privacy', 'delivery', 'zzz']);
});

test('sections are read safely from the database JSON', () => {
  assert.deepEqual(parseSections(null), []);
  assert.deepEqual(parseSections('x'), []);
  const out = parseSections([{ title: 'A', points: ['one', '  ', 3] }, { title: 'B' }, null, { title: 'C', points: [] }]);
  assert.deepEqual(out, [{ title: 'A', points: ['one'] }]);
});
