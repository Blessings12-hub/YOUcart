import assert from 'node:assert/strict';
import { test } from 'node:test';

import { formProgress } from './progress';

test('an empty form is at the start and a finished one at 100', () => {
  assert.deepEqual(formProgress(10, 10), { done: 0, total: 10, percent: 0 });
  assert.deepEqual(formProgress(10, 0), { done: 10, total: 10, percent: 100 });
  assert.deepEqual(formProgress(8, 2), { done: 6, total: 8, percent: 75 });
});

test('odd numbers never break the bar', () => {
  assert.equal(formProgress(0, 0).total, 1);
  assert.equal(formProgress(5, 9).percent, 0);
  assert.equal(formProgress(5, -3).percent, 100);
});
