import assert from 'node:assert/strict';
import test from 'node:test';

import { LIVE_PROJECT_REF, TEST_PROJECT_REF, addressProblem, appEnvOf, databaseProblem } from './appEnv';

test('only the exact word test makes a test copy', () => {
  assert.equal(appEnvOf('test'), 'test');
  assert.equal(appEnvOf(' TEST '), 'test');
  assert.equal(appEnvOf('live'), 'live');
  assert.equal(appEnvOf(undefined), 'live');
  assert.equal(appEnvOf(''), 'live');
  assert.equal(appEnvOf('testing'), 'live');
});

test('a test copy pointed at the live database is stopped', () => {
  assert.ok(addressProblem('test', `https://${LIVE_PROJECT_REF}.supabase.co`));
  assert.equal(addressProblem('test', `https://${TEST_PROJECT_REF}.supabase.co`), null);
});

test('a live copy pointed at the test database is stopped', () => {
  assert.ok(addressProblem('live', `https://${TEST_PROJECT_REF}.supabase.co`));
  assert.equal(addressProblem('live', `https://${LIVE_PROJECT_REF}.supabase.co`), null);
  assert.equal(addressProblem('live', undefined), null);
});

test('the database answer is checked, and unknown answers never block', () => {
  assert.equal(databaseProblem('live', 'live'), null);
  assert.equal(databaseProblem('test', 'test'), null);
  assert.ok(databaseProblem('test', 'live'));
  assert.ok(databaseProblem('live', 'test'));
  assert.equal(databaseProblem('live', null), null);
  assert.equal(databaseProblem('test', 'something else'), null);
});
