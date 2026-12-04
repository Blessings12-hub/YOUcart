import assert from 'node:assert/strict';
import test from 'node:test';

import { activeUser, onUserChange, setActiveUser } from './userScope';

test('stores are told when a different person signs in, and only then', () => {
  const seen: (string | null)[] = [];
  const off = onUserChange((u) => seen.push(u));
  assert.equal(setActiveUser('a'), true);
  assert.equal(setActiveUser('a'), false);
  assert.equal(setActiveUser(null), true);
  assert.equal(setActiveUser('b'), true);
  assert.deepEqual(seen, ['a', null, 'b']);
  assert.equal(activeUser(), 'b');
  off();
  setActiveUser('c');
  assert.deepEqual(seen, ['a', null, 'b']);
});

test('one failing store does not stop the others', () => {
  const seen: string[] = [];
  const off1 = onUserChange(() => { throw new Error('boom'); });
  const off2 = onUserChange((u) => seen.push(String(u)));
  const warn = console.warn; console.warn = () => undefined;
  setActiveUser('z');
  console.warn = warn;
  assert.deepEqual(seen, ['z']);
  off1(); off2();
});
