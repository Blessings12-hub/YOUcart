import assert from 'node:assert/strict';
import test from 'node:test';

import { businessRequiredChecks, checkLabel, outstanding, requiredCallRoles, SELLER_REQUIRED_CHECKS } from './verificationChecks';

test('a registered business needs the registry and ownership checks, an informal trader does not', () => {
  assert.ok(businessRequiredChecks(true, false).includes('registry_lookup'));
  assert.ok(businessRequiredChecks(true, false).includes('ownership_review'));
  assert.ok(!businessRequiredChecks(true, false).includes('permit_check'));
  assert.ok(businessRequiredChecks(true, true).includes('permit_check'));
  assert.deepEqual(businessRequiredChecks(false, true), ['address_check', 'trading_activity', 'authority_confirmed']);
});

test('only a passed result clears a check', () => {
  const items = [
    { check: 'name_matches_id', result: 'passed' as const },
    { check: 'photo_matches_selfie', result: 'inconclusive' as const },
    { check: 'documents_genuine', result: 'failed' as const },
  ];
  assert.deepEqual(outstanding(items, SELLER_REQUIRED_CHECKS), ['photo_matches_selfie', 'id_number_consistent', 'documents_genuine', 'address_proof_matches', 'address_proof_recent']);
});

test('calls required before approval', () => {
  assert.deepEqual(requiredCallRoles('seller_application', false), ['applicant']);
  assert.deepEqual(requiredCallRoles('business_application', true), ['business', 'representative']);
  assert.deepEqual(requiredCallRoles('business_application', false), ['representative']);
});

test('every check has readable words', () => {
  for (const k of SELLER_REQUIRED_CHECKS) assert.notEqual(checkLabel(k), k);
  assert.equal(checkLabel('something_new'), 'something new');
});
