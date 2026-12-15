import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  ALL_OFF, campaignError, etaText, feeMonths, feeWarning, isInZambia, mapsLink, parseFeeValue, planTotal, reasonError, secondsAgoText, toBuyerQuote,
  isRegionKey, toFlags, toMyFees, toSellerQuote, toSwitchRows, toTrackView,
} from './switches';

test('every switch is off unless the server says exactly true', () => {
  assert.deepEqual(toFlags(null), ALL_OFF);
  assert.deepEqual(toFlags('yes'), ALL_OFF);
  assert.equal(toFlags({ 'payments.enabled': 'true' })['payments.enabled'], false);
  assert.equal(toFlags({ 'payments.enabled': 1 })['payments.enabled'], false);
  assert.equal(toFlags({ 'payments.enabled': true })['payments.enabled'], true);
  assert.equal(toFlags({ 'made.up': true })['plans.enabled'], false);
});

test('switch rows ignore unknown keys', () => {
  const rows = toSwitchRows([{ key: 'plans.enabled', on: true, label: 'Plans', needs: 'Prices' }, { key: 'nope', on: true }, null]);
  assert.equal(rows.length, 1);
  assert.equal(rows[0]!.on, true);
  assert.deepEqual(toSwitchRows('x'), []);
});

test('a reason is needed to change a switch', () => {
  assert.notEqual(reasonError('  '), null);
  assert.notEqual(reasonError('ok'), null);
  assert.equal(reasonError('Partner agreed'), null);
});

test('buyer and seller quotes are read from the server', () => {
  const b = toBuyerQuote({ active: true, agreed: true, item_zmw: '1000', delivery_fee_zmw: 50, service_fee_zmw: '20.00', total_zmw: 1070 });
  assert.deepEqual(b, { active: true, agreed: true, item: 1000, delivery: 50, serviceFee: 20, total: 1070 });
  assert.equal(toBuyerQuote({ commission_zmw: 4 }), null);
  const s = toSellerQuote({ active: true, agreed: false, item_zmw: 1000, commission_pct: 4, commission_zmw: 40, you_keep_zmw: 960 });
  assert.equal(s?.youKeep, 960);
  assert.equal(toSellerQuote(null), null);
});

test('fees owed are summed and bad numbers become 0', () => {
  const f = toMyFees({ owed_zmw: 'abc', paid_zmw: 10, entries: [{ id: 'a', kind: 'commission', amount_zmw: 40, status: 'accrued', created_at: 'x' }] });
  assert.equal(f.owed, 0);
  assert.equal(f.paid, 10);
  assert.equal(f.entries[0]!.amount, 40);
  assert.deepEqual(toMyFees(null).entries, []);
});

test('fee values are checked against the same limits as the database', () => {
  assert.deepEqual(parseFeeValue('fees.commission.percent', '4'), { value: 4 });
  assert.deepEqual(parseFeeValue('fees.commission.percent', '2,5'), { value: 2.5 });
  assert.ok('error' in parseFeeValue('fees.commission.percent', '40'));
  assert.ok('error' in parseFeeValue('fees.commission.percent', '-1'));
  assert.ok('error' in parseFeeValue('fees.commission.percent', 'four'));
  assert.ok('error' in parseFeeValue('payments.enabled', '1'));
});

test('tracking view is off, idle or live', () => {
  assert.deepEqual(toTrackView(null), { enabled: false });
  assert.deepEqual(toTrackView({ enabled: false }), { enabled: false });
  assert.deepEqual(toTrackView({ enabled: true, active: false }), { enabled: true, active: false });
  const v = toTrackView({ enabled: true, active: true, status: 'in_transit', last: { lat: -15.4, lng: 28.3, at: '2026-01-01T10:00:00Z' }, stale: true, trail: [{ lat: -15.4, lng: 28.3 }] });
  assert.equal(v.enabled && v.active && v.stale, true);
  const none = toTrackView({ enabled: true, active: true, status: 'assigned', last: null });
  assert.equal(none.enabled && none.active && none.last, null);
});

test('Zambia box, map link and relative time', () => {
  assert.equal(isInZambia(-15.4167, 28.2833), true);
  assert.equal(isInZambia(51.5, -0.1), false);
  assert.equal(isInZambia(NaN, 28), false);
  assert.equal(mapsLink(-15.4167, 28.2833), 'https://www.google.com/maps/search/?api=1&query=-15.41670,28.28330');
  const now = Date.parse('2026-01-01T10:10:00Z');
  assert.equal(secondsAgoText('2026-01-01T10:09:40Z', now), 'just now');
  assert.equal(secondsAgoText('2026-01-01T10:05:00Z', now), '5 min ago');
  assert.equal(secondsAgoText('2026-01-01T07:10:00Z', now), '3 h ago');
});

test('an arrival time is always called an estimate', () => {
  const now = Date.parse('2026-01-01T10:00:00Z');
  assert.equal(etaText(null, null, now), null);
  assert.match(etaText('2026-01-01T10:30:00Z', 'provider', now)!, /About 30 min away \(estimate from the delivery partner\)/);
  assert.match(etaText('2026-01-01T10:00:00Z', 'routing', now)!, /estimate/);
});

test('campaign and plan checks', () => {
  assert.notEqual(campaignError('x', 'long enough brief here'), null);
  assert.notEqual(campaignError('Easter sale', 'short'), null);
  assert.equal(campaignError('Easter sale', 'Please advertise my shop sale'), null);
  assert.equal(planTotal({ code: 'a', name: 'A', pricePerMonth: 120, perks: [] }, 3), 360);
});

test('feeMonths groups by month, newest first', () => {
  const entries = [
    { id: 'a', kind: 'commission', amount: 40, status: 'accrued', note: null, createdAt: '2026-11-03T10:00:00Z' },
    { id: 'b', kind: 'commission', amount: 10, status: 'collected', note: null, createdAt: '2026-11-20T10:00:00Z' },
    { id: 'c', kind: 'verification', amount: 50, status: 'accrued', note: 'Badge', createdAt: '2026-12-01T10:00:00Z' },
    { id: 'd', kind: 'plan', amount: 5, status: 'waived', note: null, createdAt: 'not a date' },
  ];
  const months = feeMonths(entries);
  assert.deepEqual(months.map((m) => m.label), ['December 2026', 'November 2026']);
  assert.equal(months[1]?.owed, 40);
  assert.equal(months[1]?.paid, 10);
  assert.equal(months[0]?.entries.length, 1);
});

test('feeWarning speaks only when it matters', () => {
  const base = { owed: 0, paid: 0, blocked: false, limit: 0, overdueDays: 0, oldestDays: 0, payInstructions: '', entries: [] };
  assert.equal(feeWarning(base), null);
  assert.equal(feeWarning({ ...base, owed: 50 }), null);
  assert.match(feeWarning({ ...base, owed: 250, limit: 300 }) ?? '', /pause at K300/);
  assert.match(feeWarning({ ...base, owed: 20, overdueDays: 30, oldestDays: 25 }) ?? '', /25 days/);
  assert.match(feeWarning({ ...base, owed: 400, limit: 300, blocked: true }) ?? '', /Pay it to post new listings/);
});

test('toMyFees reads the new fields and survives old answers', () => {
  const f = toMyFees({ owed_zmw: 12, paid_zmw: 3, blocked: true, limit_zmw: 300, overdue_days: 30, oldest_days: 4, pay_instructions: 'Pay MTN', entries: [] });
  assert.equal(f.blocked, true);
  assert.equal(f.limit, 300);
  assert.equal(f.payInstructions, 'Pay MTN');
  const old = toMyFees({ owed_zmw: 1, paid_zmw: 0, entries: [] });
  assert.equal(old.blocked, false);
  assert.equal(old.payInstructions, '');
});

test('province switches are kept in the switch list', () => {
  const rows = toSwitchRows([
    { key: 'region.copperbelt.enabled', on: true, label: 'Copperbelt province', needs: 'x' },
    { key: 'region.north_western.enabled', on: false, label: 'North-Western province', needs: 'x' },
    { key: 'region.bad key.enabled', on: true, label: 'nope', needs: '' },
    { key: 'made.up', on: true, label: 'nope', needs: '' },
  ]);
  assert.deepEqual(rows.map((r) => r.key), ['region.copperbelt.enabled', 'region.north_western.enabled']);
  assert.equal(rows[0]?.on, true);
  assert.equal(isRegionKey('region.lusaka.enabled'), true);
  assert.equal(isRegionKey('payments.enabled'), false);
});
