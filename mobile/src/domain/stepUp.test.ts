import assert from 'node:assert/strict';
import { test } from 'node:test';

import { isStepUpError, needsStepUp } from './stepUp';

test('a code is needed only when two-factor is on and this sign-in has not used it', () => {
  assert.equal(needsStepUp('aal1', 'aal2'), true);
  assert.equal(needsStepUp('aal2', 'aal2'), false);
  assert.equal(needsStepUp('aal1', 'aal1'), false);
  assert.equal(needsStepUp(undefined, undefined), false);
});

test('the Supabase "AAL2 session is required" message is recognised', () => {
  assert.equal(isStepUpError('AAL2 session is required to update email or password when MFA is enabled.'), true);
  assert.equal(isStepUpError('insufficient_aal'), true);
  assert.equal(isStepUpError('This number is already registered'), false);
});
