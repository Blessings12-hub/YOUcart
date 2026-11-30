import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isFresh, readSnapshot, writeSnapshot, type SnapshotStore } from './snapshot';

function memoryStore(): SnapshotStore & { data: Map<string, string> } {
  const data = new Map<string, string>();
  return { data, getItem: async (k) => data.get(k) ?? null, setItem: async (k, v) => { data.set(k, v); } };
}

test('a saved result comes back while it is fresh', async () => {
  const store = memoryStore();
  await writeSnapshot('hub', { a: 1 }, store, 1000);
  assert.deepEqual(await readSnapshot('hub', 5000, store, 3000), { a: 1 });
});

test('an old result is not used', async () => {
  const store = memoryStore();
  await writeSnapshot('hub', { a: 1 }, store, 1000);
  assert.equal(await readSnapshot('hub', 5000, store, 7000), null);
});

test('missing or broken data is simply ignored', async () => {
  const store = memoryStore();
  assert.equal(await readSnapshot('none', 5000, store, 1), null);
  store.data.set('youcart.snapshot.v1.bad', '{not json');
  assert.equal(await readSnapshot('bad', 5000, store, 1), null);
  const broken: SnapshotStore = { getItem: async () => { throw new Error('x'); }, setItem: async () => { throw new Error('x'); } };
  assert.equal(await readSnapshot('k', 5000, broken, 1), null);
  await writeSnapshot('k', 1, broken, 1); // must not throw
});

test('a clock set in the future does not make a snapshot last forever', () => {
  assert.equal(isFresh(10_000_000, 1000, 5000), false);
  assert.equal(isFresh(1000, 2000, 5000), true);
});
