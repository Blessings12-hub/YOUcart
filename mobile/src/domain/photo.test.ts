import assert from 'node:assert/strict';
import { test } from 'node:test';

import { photoResizeFor } from './photo';

test('small photos are left alone', () => {
  assert.equal(photoResizeFor(1200, 900), null);
  assert.equal(photoResizeFor(1600, 1600), null);
});

test('wide photos are limited by width, tall photos by height, so the shape is kept', () => {
  assert.deepEqual(photoResizeFor(4000, 3000), { width: 1600 });
  assert.deepEqual(photoResizeFor(3000, 4000), { height: 1600 });
  assert.deepEqual(photoResizeFor(1200, 5000), { height: 1600 });
});

test('bad sizes do not break anything', () => {
  assert.equal(photoResizeFor(0, 0), null);
  assert.equal(photoResizeFor(NaN, 100), null);
});

import { thumbPathFor, THUMB_MAX_EDGE } from './photo';
test('thumbPathFor puts _t before .jpg and leaves other names alone', () => {
  assert.equal(thumbPathFor('u/l/0.jpg'), 'u/l/0_t.jpg');
  assert.equal(thumbPathFor('u/l/0.png'), 'u/l/0.png');
  assert.equal(THUMB_MAX_EDGE, 480);
});
