import assert from 'node:assert/strict';
import test from 'node:test';

import { badgeText, toCounts } from './unread';

test('counts are added up per chat and in total', () => {
  const c = toCounts([{ conversation_id: 'a', unread: 2 }, { conversation_id: 'b', unread: '3' }, { conversation_id: 'c', unread: 0 }]);
  assert.deepEqual(c, { total: 5, byChat: { a: 2, b: 3 } });
  assert.deepEqual(toCounts(null), { total: 0, byChat: {} });
});

test('the badge shows nothing for zero and 99+ for a lot', () => {
  assert.equal(badgeText(0), undefined);
  assert.equal(badgeText(7), '7');
  assert.equal(badgeText(100), '99+');
});
