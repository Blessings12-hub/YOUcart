import assert from 'node:assert/strict';
import test from 'node:test';

import { STAFF_MENU_KEYS, staffMenu } from './staffMenu';

const keys = (roles: Parameters<typeof staffMenu>[0]) => staffMenu(roles).flatMap((s) => s.items.map((i) => i.key));

test('no role, no menu', () => assert.deepEqual(staffMenu([]), []));

test('each role sees only its own tools, plus the shared team tools', () => {
  assert.deepEqual(keys(['finance']), ['staff_alerts', 'finance', 'money', 'operations', 'stats', 'media_ask', 'jobs', 'votes', 'birthdays']);
  assert.deepEqual(keys(['moderator']), ['staff_alerts', 'listings', 'second_review', 'audit_sample', 'appeals', 'promotions', 'flags', 'reports', 'users', 'cases', 'money', 'operations', 'stats', 'media_ask', 'jobs', 'votes', 'birthdays']);
  assert.ok(keys(['support']).includes('cases') && keys(['support']).includes('support_numbers'));
  assert.ok(keys(['moderator']).includes('cases') && !keys(['moderator']).includes('support_numbers'));
  assert.ok(keys(['support']).includes('helpdesk') && keys(['support']).includes('verifications'));
  assert.ok(!keys(['support']).includes('listings') && !keys(['support']).includes('finance'));
  assert.ok(keys(['tech_admin']).includes('team') && keys(['tech_admin']).includes('audit'));
  assert.ok(!keys(['tech_admin']).includes('finance') && !keys(['moderator']).includes('team'));
});

test('support reaches seller and business applications from the Staff tools home', () => {
  for (const k of ['seller_apps', 'business_apps']) {
    assert.ok(keys(['support']).includes(k), k);
    for (const r of ['moderator', 'finance', 'tech_admin', 'media'] as const) assert.ok(!keys([r]).includes(k), `${r} ${k}`);
  }
  const rows = staffMenu(['support']).flatMap((s) => s.items);
  assert.equal(rows.find((i) => i.key === 'business_apps')?.href, '/trust/business-applications');
  assert.equal(rows.find((i) => i.key === 'seller_apps')?.href, '/trust/seller-applications');
});

test('keys are unique, every row has a note, and empty sections are dropped', () => {
  assert.equal(new Set(STAFF_MENU_KEYS).size, STAFF_MENU_KEYS.length);
  for (const s of staffMenu(['finance', 'moderator', 'support', 'tech_admin'])) {
    assert.ok(s.items.length > 0);
    for (const i of s.items) assert.ok(i.note.length > 10 && i.href.startsWith('/'));
  }
  assert.ok(!staffMenu(['finance']).some((s) => s.title === 'Moderation'));
});

test('Media rows follow permissions, not just the role', () => {
  const media = ['media.access', 'media.requests'];
  assert.ok(keys(['media']).includes('jobs'));
  assert.ok(!keys(['media']).includes('media'));
  assert.deepEqual(staffMenu(['media'], media).flatMap((s) => s.items.map((i) => i.key)).filter((k) => k.startsWith('media')), ['media']);
  assert.ok(keys(['support']).includes('media_ask'));
  assert.ok(!keys(['support']).includes('media') && !keys(['support']).includes('media_people'));
  assert.ok(keys(['tech_admin']).includes('media_people'));
  const m = staffMenu(['media'], media).flatMap((s) => s.items.map((i) => i.key));
  for (const forbidden of ['finance', 'verifications', 'users', 'team', 'audit', 'listings']) assert.ok(!m.includes(forbidden));
});

test('the app health page is for technical administrators only', () => {
  assert.ok(keys(['tech_admin']).includes('health'));
  for (const r of ['support', 'moderator', 'finance'] as const) assert.ok(!keys([r]).includes('health'), r);
});

test('delivery administration shows only to appointed delivery administrators; appointing them is for technical administrators', () => {
  const keys2 = (roles: Parameters<typeof staffMenu>[0], perms: string[]) => staffMenu(roles, perms).flatMap((s) => s.items.map((i) => i.key));
  assert.ok(keys2([], ['delivery.admin']).includes('delivery_admin'));
  assert.ok(!keys2(['tech_admin'], []).includes('delivery_admin'), 'a technical admin is not automatically a delivery administrator');
  assert.ok(keys2(['tech_admin'], []).includes('delivery_team'));
  for (const r of ['support', 'moderator', 'finance'] as const) assert.ok(!keys2([r], []).includes('delivery_team'), r);
  assert.ok(!keys2(['support'], []).includes('delivery_admin'));
});
