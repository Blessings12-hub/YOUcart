import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  allChecked, emptyChecklist, missingChecks, proofBlocksApproval, reasonNeedsNote, reasonsFor, reviewProblem, sellerLine, toReasons, toReviewContext,
} from './moderation';

const all = toReasons([
  { code: 'fake_photo', kind: 'reject', label: 'Fake' }, { code: 'other_reject', kind: 'reject', label: 'Other' },
  { code: 'photos_unclear', kind: 'changes', label: 'Unclear' }, { code: 'bad', kind: 'nope', label: 'x' }, 5,
]);

test('toReasons keeps only well-formed reasons', () => {
  assert.equal(all.length, 3);
  assert.deepEqual(toReasons(null), []);
});

test('reasonsFor gives the right list for each decision', () => {
  assert.deepEqual(reasonsFor(all, 'rejected').map((r) => r.code), ['fake_photo', 'other_reject']);
  assert.deepEqual(reasonsFor(all, 'changes_requested').map((r) => r.code), ['photos_unclear']);
  assert.deepEqual(reasonsFor(all, 'approved'), []);
});

test('checklist: approving needs every tick', () => {
  const c = emptyChecklist();
  assert.equal(allChecked(c), false);
  assert.equal(missingChecks(c).length, 4);
  const full = { photos_real: true, title_matches: true, price_realistic: true, category_right: true };
  assert.equal(allChecked(full), true);
  assert.equal(missingChecks({ ...full, price_realistic: false }).length, 1);
});

test('reviewProblem explains what is missing', () => {
  const full = { photos_real: true, title_matches: true, price_realistic: true, category_right: true };
  assert.match(reviewProblem(null, full, null, '', false), /Choose/);
  assert.match(reviewProblem('approved', emptyChecklist(), null, '', false), /Tick every check/);
  assert.equal(reviewProblem('approved', full, null, '', false), '');
  assert.match(reviewProblem('approved', full, null, 'short', true), /matches another listing/);
  assert.equal(reviewProblem('approved', full, null, 'Checked both items, two units', true), '');
  assert.match(reviewProblem('rejected', full, null, '', false), /reason/);
  assert.match(reviewProblem('rejected', full, 'other_reject', 'short', false), /Explain/);
  assert.equal(reviewProblem('changes_requested', emptyChecklist(), 'photos_unclear', '', false), '');
  assert.equal(reasonNeedsNote('other_changes'), true);
  assert.equal(reasonNeedsNote('fake_photo'), false);
});

test('proof blocks approval only while open or waiting for a decision', () => {
  for (const s of ['open', 'submitted']) assert.equal(proofBlocksApproval(s), true);
  for (const s of ['accepted', 'refused', 'expired', null, undefined]) assert.equal(proofBlocksApproval(s as string | null | undefined), false);
});

test('toReviewContext copes with missing data and reads proof replies', () => {
  const empty = toReviewContext(null);
  assert.equal(empty.completedSales, 0);
  assert.equal(empty.proof, null);
  const c = toReviewContext({ seller_level: 'identity_verified', completed_sales: 1, recent_problems: 2, proof: { id: 'p', kind: 'serial_or_imei', status: 'submitted', reply: 'IMEI 1', expires_at: 'x' } });
  assert.equal(c.proof?.reply, 'IMEI 1');
  assert.equal(sellerLine(c), 'ID verified · 1 completed sale · 2 confirmed problems in 90 days');
  assert.equal(sellerLine(toReviewContext({ seller_level: 'unverified' })), 'Not verified · 0 completed sales · no confirmed problems in 90 days');
});

import { sellerState } from './sellerTools';

test('a listing sent back for changes shows as Needs changes, not Not approved', () => {
  assert.equal(sellerState('active', 'rejected', 'changes_requested').label, 'Needs changes');
  assert.equal(sellerState('active', 'rejected', 'rejected').label, 'Not approved');
  assert.equal(sellerState('active', 'rejected').label, 'Not approved');
});
