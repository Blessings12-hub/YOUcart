import assert from 'node:assert/strict';
import { test } from 'node:test';

import { authLinkProblemText, parseAuthLink } from './authLink';

test('a password reset link gives the two tokens', () => {
  const l = parseAuthLink('https://youcart-mobile.vercel.app/reset-password#access_token=AAA&refresh_token=BBB&expires_in=3600&token_type=bearer&type=recovery');
  assert.deepEqual(l, { status: 'session', kind: 'recovery', accessToken: 'AAA', refreshToken: 'BBB' });
});

test('a confirmed sign-up and a changed email are told apart', () => {
  assert.equal((parseAuthLink('https://a.app/#access_token=A&refresh_token=B&type=signup') as { kind: string }).kind, 'signup');
  assert.equal((parseAuthLink('youcart://reset-password#access_token=A&refresh_token=B&type=email_change') as { kind: string }).kind, 'email_change');
  assert.equal((parseAuthLink('https://a.app/#access_token=A&refresh_token=B') as { kind: string }).kind, 'other');
});

test('an expired link is reported with its code', () => {
  const l = parseAuthLink('https://a.app/#error=access_denied&error_code=otp_expired&error_description=Email+link+is+invalid+or+has+expired');
  assert.deepEqual(l, { status: 'error', code: 'otp_expired', message: 'Email link is invalid or has expired' });
});

test('ordinary addresses are ignored', () => {
  assert.deepEqual(parseAuthLink('https://a.app/search?q=bike'), { status: 'none' });
  assert.deepEqual(parseAuthLink('https://a.app/#section'), { status: 'none' });
  assert.deepEqual(parseAuthLink('https://a.app/#access_token=only'), { status: 'none' });
  assert.deepEqual(parseAuthLink(null), { status: 'none' });
});

test('problem text is plain', () => {
  assert.match(authLinkProblemText('otp_expired'), /expired or was already used/);
  assert.match(authLinkProblemText('weird'), /did not work/);
});
