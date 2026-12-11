import assert from 'node:assert/strict';
import { test } from 'node:test';

import { clampStep } from './steps';

test('a step stays inside the list', () => {
  assert.equal(clampStep(-2, 5), 0);
  assert.equal(clampStep(2, 5), 2);
  assert.equal(clampStep(9, 5), 4);
  assert.equal(clampStep(3, 1), 0);
  assert.equal(clampStep(Number.NaN, 5), 0);
});
