import assert from 'node:assert/strict';
import { test } from 'node:test';

import { TAB_BAR_CONTENT, tabBarMetrics } from './tabBar';

test('the bar grows by the system button area so icons stay above it', () => {
  assert.deepEqual(tabBarMetrics(48), { height: TAB_BAR_CONTENT + 48, paddingBottom: 48 });
});

test('with no system area the bar keeps a small gap', () => {
  assert.deepEqual(tabBarMetrics(0), { height: TAB_BAR_CONTENT, paddingBottom: 6 });
});

test('a bad value counts as no system area', () => {
  assert.deepEqual(tabBarMetrics(Number.NaN), { height: TAB_BAR_CONTENT, paddingBottom: 6 });
  assert.deepEqual(tabBarMetrics(-5), { height: TAB_BAR_CONTENT, paddingBottom: 6 });
});
