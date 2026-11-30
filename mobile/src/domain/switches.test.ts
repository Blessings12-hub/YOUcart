import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  ALL_OFF, campaignError, etaText, isInZambia, mapsLink, parseFeeValue, planTotal, reasonError, secondsAgoText, toBuyerQuote,
  toFlags, toMyFees, toSellerQuote, toSwitchRows, toTrackView,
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
