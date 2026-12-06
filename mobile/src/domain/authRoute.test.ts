import assert from 'node:assert/strict';
import { test } from 'node:test';

import { authRoute } from './authRoute';

test('each choice on the picker opens the right screen', () => {
  assert.deepEqual(authRoute('email', 'in'), { pathname: '/sign-in' });
  assert.deepEqual(authRoute('email', 'up'), { pathname: '/sign-up' });
  assert.deepEqual(authRoute('phone', 'in'), { pathname: '/phone', params: { mode: 'in' } });
  assert.deepEqual(authRoute('phone', 'up'), { pathname: '/phone', params: { mode: 'up' } });
});
