import assert from 'node:assert/strict';
import test from 'node:test';

import { visibleRails, type RailKey } from './rails';

const counts = (o: Partial<Record<RailKey, number>>) =>
  ({ promoted: 0, featured: 0, recommended: 0, trending: 0, recent: 0, ...o }) as Record<RailKey, number>;

test('empty shelves are never shown', () => {
  assert.deepEqual([...visibleRails(counts({}))], []);
});

test('a quiet marketplace shows everything it has', () => {
  assert.deepEqual([...visibleRails(counts({ featured: 2, trending: 4 }))].sort(), ['featured', 'trending']);
});

test('at most three, and Promoted always keeps its place', () => {
  const all = visibleRails(counts({ promoted: 1, featured: 5, recommended: 5, trending: 5, recent: 5 }));
  assert.equal(all.size, 3);
  assert.ok(all.has('promoted'));
  assert.ok(all.has('recommended'));
  assert.ok(all.has('recent'));
  assert.ok(!all.has('trending'));
});
