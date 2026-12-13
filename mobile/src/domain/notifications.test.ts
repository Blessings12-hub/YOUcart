import assert from 'node:assert/strict';
import test from 'node:test';

import { canTurnOff, relativeTime, routeForNotification, unreadLabel } from './notifications';

test('links open only known screens', () => {
  assert.equal(routeForNotification('/order/abc-123'), '/order/abc-123');
  assert.equal(routeForNotification('/chat/9f'), '/chat/9f');
  assert.equal(routeForNotification('/account'), '/(tabs)/account');
  assert.equal(routeForNotification('/admin/audit'), null);
  assert.equal(routeForNotification('/order/../admin'), null);
  assert.equal(routeForNotification('//evil.example'), null);
  assert.equal(routeForNotification('https://evil.example'), null);
  assert.equal(routeForNotification(null), null);
  assert.equal(routeForNotification('/'), null);
});

test('a staff vote link opens that vote, but no other staff screen is reachable from a notification', () => {
  assert.equal(routeForNotification('/admin/votes/0b6c1f0e-1111-4222-8333-444455556666'), '/admin/votes/0b6c1f0e-1111-4222-8333-444455556666');
  assert.equal(routeForNotification('/admin/votes'), null);
  assert.equal(routeForNotification('/admin/votes/new'), null);
  assert.equal(routeForNotification('/admin/team'), null);
  assert.equal(routeForNotification('/admin/votes/../team'), null);
});

test('a birthday board link opens that board, and nothing else under /admin/birthdays', () => {
  assert.equal(routeForNotification('/admin/birthdays/0b6c1f0e-1111-4222-8333-444455556666'), '/admin/birthdays/0b6c1f0e-1111-4222-8333-444455556666');
  assert.equal(routeForNotification('/admin/birthdays'), null);
  assert.equal(routeForNotification('/admin/birthdays/reports'), null);
  assert.equal(routeForNotification('/admin/birthdays/mine'), null);
  assert.equal(routeForNotification('/admin/birthdays/../team'), null);
});

test('the staff category can be muted', () => {
  assert.equal(canTurnOff('staff'), true);
});

test('unread label caps at 99+', () => {
  assert.equal(unreadLabel(0), '');
  assert.equal(unreadLabel(7), '7');
  assert.equal(unreadLabel(250), '99+');
});

test('account notices cannot be turned off', () => {
  assert.equal(canTurnOff('account'), false);
  assert.equal(canTurnOff('orders'), true);
});

test('relative time', () => {
  const now = new Date('2026-11-22T12:00:00Z');
  assert.equal(relativeTime('2026-11-22T11:59:40Z', now), 'Just now');
  assert.equal(relativeTime('2026-11-22T11:30:00Z', now), '30 min ago');
  assert.equal(relativeTime('2026-11-22T09:00:00Z', now), '3 h ago');
  assert.equal(relativeTime('2026-11-20T12:00:00Z', now), '2 d ago');
  assert.equal(relativeTime('2026-10-01T12:00:00Z', now), '2026-10-01');
  assert.equal(relativeTime('nonsense', now), '');
});

test('every kind of link the database sends opens the screen it is about', () => {
  const id = '0b6c1f0e-1111-4222-8333-444455556666';
  const cases: [string, string][] = [
    [`/selling/listing/${id}`, `/selling/listing/${id}`],
    ['/selling/listings', '/selling/listings'],
    [`/business/manage/${id}/inventory`, `/business/manage/${id}/inventory`],
    [`/business/manage/${id}/imports/${id}`, `/business/manage/${id}/imports/${id}`],
    ['/business/invitations', '/business/invitations'],
    [`/support/${id}`, `/support/${id}`],
    [`/media/item/${id}`, `/media/item/${id}`],
    ['/media/requests', '/media/requests'],
    ['/trust/applications', '/trust/applications'],
    ['/verify/seller', '/verify/seller'],
    ['/verify/business', '/verify/business'],
    ['/account/cases', '/account/cases'],
    ['/growth', '/growth'],
    ['/fees', '/fees'],
    ['/promote/campaigns', '/growth'],
    ['/settings', '/growth'],
    [`/admin/case/${id}`, `/admin/case/${id}`],
  ];
  for (const [link, route] of cases) assert.equal(routeForNotification(link), route, link);
  assert.equal(routeForNotification('/admin/team'), null);
  assert.equal(routeForNotification('/selling/listing/x/../../admin'), null);
});

test('staff alerts open the exact ticket, report, dispute or application', () => {
  const id = '3f2a9c1e-1111-4222-8333-444455556666';
  for (const link of [`/helpdesk/ticket/${id}`, `/admin/report/${id}`, `/admin/dispute/${id}`, `/trust/seller-application/${id}`, `/trust/business-application/${id}`, '/admin/appeals', '/admin/listings']) {
    assert.equal(routeForNotification(link), link);
  }
  assert.equal(routeForNotification('/helpdesk/ticket/../../admin'), null);
});
