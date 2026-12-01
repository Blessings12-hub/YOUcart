import assert from 'node:assert/strict';
import { test } from 'node:test';

import { passwordProblem, signInWait } from './password';

test('short, common and obvious passwords are refused', () => {
  assert.notEqual(passwordProblem('abc', 'a@b.com'), null);
  assert.notEqual(passwordProblem('Password123', 'a@b.com'), null);
  assert.notEqual(passwordProblem('aaaaaaaaaa', 'a@b.com'), null);
  assert.notEqual(passwordProblem('blessings99!', 'blessings@mail.com'), null);
  assert.equal(passwordProblem('tr4in-Lusaka-sunset', 'blessings@mail.com'), null);
});

test('five wrong tries in a minute make the button wait', () => {
  const now = 100_000;
  assert.equal(signInWait([], now), 0);
  assert.equal(signInWait([now - 1000, now - 2000, now - 3000, now - 4000], now), 0);
  const five = [now - 10_000, now - 8000, now - 6000, now - 4000, now - 2000];
  assert.equal(signInWait(five, now), 50);
  assert.equal(signInWait(five, now + 51_000), 0);
});

test('old failures are forgotten', () => {
  const now = 1_000_000;
  assert.equal(signInWait([now - 90_000, now - 80_000, now - 70_000, now - 65_000, now - 61_000], now), 0);
});
