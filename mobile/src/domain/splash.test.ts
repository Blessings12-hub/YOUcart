import assert from 'node:assert/strict';
import { test } from 'node:test';

import { SPLASH_MAX_MS, SPLASH_MIN_MS, SPLASH_TAGLINE, splashFinished } from './splash';

test('the opening screen shows for at least a few seconds even if the app is ready at once', () => {
  assert.equal(splashFinished(0, true), false);
  assert.equal(splashFinished(SPLASH_MIN_MS - 1, true), false);
  assert.equal(splashFinished(SPLASH_MIN_MS, true), true);
});

test('it waits for the app, but not forever', () => {
  assert.equal(splashFinished(SPLASH_MIN_MS + 1000, false), false);
  assert.equal(splashFinished(SPLASH_MAX_MS, false), true);
});

test('the tagline reads Buy. Sell. Deliver.', () => {
  assert.equal(SPLASH_TAGLINE.join(' '), 'Buy. Sell. Deliver.');
});
