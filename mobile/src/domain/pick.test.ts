import assert from 'node:assert/strict';
import { test } from 'node:test';

import { pickVisible } from './pick';

const items = Array.from({ length: 30 }, (_, i) => ({ id: i + 1, label: `Area ${i + 1}` }));

test('a short list is shown whole', () => {
  assert.equal(pickVisible(items.slice(0, 8), '', [], 12, false).hidden, 0);
});

test('a long list shows the limit and counts the rest', () => {
  const r = pickVisible(items, '', [], 12, false);
  assert.equal(r.visible.length, 12);
  assert.equal(r.hidden, 18);
});

test('a chosen item far down the list stays in view', () => {
  const r = pickVisible(items, '', [30], 12, false);
  assert.equal(r.visible[0]!.id, 30);
  assert.equal(r.visible.length, 12);
});

test('searching finds items past the limit, and show all shows everything', () => {
  assert.deepEqual(pickVisible(items, 'area 29', [], 12, false).visible.map((i) => i.id), [29]);
  assert.equal(pickVisible(items, '', [], 12, true).visible.length, 30);
});
