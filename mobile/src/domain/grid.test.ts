import assert from 'node:assert/strict';
import { test } from 'node:test';

import { gridFor } from '../domain/grid';

test('a phone gets two equal columns that fill the width', () => {
  const g = gridFor(390, 16, 12);
  assert.equal(g.columns, 2);
  assert.equal(g.cardWidth, Math.floor((390 - 32 - 12) / 2));
});

test('wider screens get more columns, and a tiny screen never gives a zero-width card', () => {
  assert.equal(gridFor(700).columns, 3);
  assert.equal(gridFor(1100).columns, 4);
  assert.ok(gridFor(100).cardWidth > 100);
});
