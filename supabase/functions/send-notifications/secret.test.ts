import assert from 'node:assert/strict';
import { test } from 'node:test';

import { secretMatches } from './secret';

test('a matching secret is accepted, either of two', () => {
  assert.equal(secretMatches('abc', ['abc']), true);
  assert.equal(secretMatches('two', ['one', 'two']), true);
});

test('wrong, empty, missing, shorter and longer secrets are refused', () => {
  assert.equal(secretMatches('abd', ['abc']), false);
  assert.equal(secretMatches('ab', ['abc']), false);
  assert.equal(secretMatches('abcd', ['abc']), false);
  assert.equal(secretMatches('', ['abc']), false);
  assert.equal(secretMatches(null, ['abc']), false);
  assert.equal(secretMatches(undefined, ['abc']), false);
});

test('nothing is accepted when no secret is configured', () => {
  assert.equal(secretMatches('', []), false);
  assert.equal(secretMatches('x', []), false);
  assert.equal(secretMatches('', ['']), false);
});
