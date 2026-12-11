import assert from 'node:assert/strict';
import test from 'node:test';

import {
  canDeleteForEveryone, clockTime, dayAndTime, infoLines, nextReaction, presenceLabel, tickText, ticksFor, toReactions,
} from './chatPresence';

const at = (y: number, mo: number, d: number, h: number, mi: number) => new Date(y, mo - 1, d, h, mi).toISOString();
const now = new Date(2026, 11, 11, 16, 0);

test('times read as 24-hour clock', () => {
  assert.equal(clockTime(at(2026, 12, 11, 9, 5)), '09:05');
  assert.equal(clockTime(null), '');
  assert.equal(clockTime('nonsense'), '');
});

test('last seen says today, yesterday or the date', () => {
  assert.equal(dayAndTime(at(2026, 12, 11, 14, 5), now), 'today at 14:05');
  assert.equal(dayAndTime(at(2026, 12, 10, 23, 59), now), 'yesterday at 23:59');
  assert.equal(dayAndTime(at(2026, 11, 3, 8, 0), now), '3 Nov at 08:00');
  assert.equal(dayAndTime(at(2025, 11, 3, 8, 0), now), '3 Nov 2025 at 08:00');
});

test('the presence line is empty when hidden and says Online when online', () => {
  assert.equal(presenceLabel(null), '');
  assert.equal(presenceLabel({ visible: false, online: false, lastSeenAt: null }), '');
  assert.equal(presenceLabel({ visible: true, online: true, lastSeenAt: at(2026, 12, 11, 15, 59) }, now), 'Online');
  assert.equal(presenceLabel({ visible: true, online: false, lastSeenAt: at(2026, 12, 11, 14, 5) }, now), 'Last seen today at 14:05');
  assert.equal(presenceLabel({ visible: true, online: false, lastSeenAt: null }, now), '');
});

test('ticks go sent, delivered, seen', () => {
  assert.equal(ticksFor({ id: 'pending-1', deliveredAt: null, readAt: null }), 'sending');
  assert.equal(ticksFor({ id: 'a', deliveredAt: null, readAt: null }), 'sent');
  assert.equal(ticksFor({ id: 'a', deliveredAt: 'x', readAt: null }), 'delivered');
  assert.equal(ticksFor({ id: 'a', deliveredAt: 'x', readAt: 'y' }), 'seen');
  assert.equal(tickText('sent'), '✓');
  assert.equal(tickText('seen'), '✓✓');
});

test('message info shows each time', () => {
  const lines = infoLines({ createdAt: at(2026, 12, 11, 14, 0), deliveredAt: at(2026, 12, 11, 14, 1), readAt: null }, now);
  assert.deepEqual(lines, [
    { label: 'Sent', value: 'today at 14:00' },
    { label: 'Delivered', value: 'today at 14:01' },
    { label: 'Seen', value: 'Not yet' },
  ]);
});

test('delete for everyone: own, recent and not already deleted', () => {
  const m = { createdAt: at(2026, 12, 11, 15, 0), mine: true, deleted: false };
  assert.equal(canDeleteForEveryone(m, 2880, now), true);
  assert.equal(canDeleteForEveryone({ ...m, mine: false }, 2880, now), false);
  assert.equal(canDeleteForEveryone({ ...m, deleted: true }, 2880, now), false);
  assert.equal(canDeleteForEveryone({ ...m, createdAt: at(2026, 12, 1, 15, 0) }, 2880, now), false);
});

test('reactions are read safely and tapping toggles', () => {
  assert.deepEqual(toReactions([{ emoji: '👍', count: 2, mine: true }, { emoji: '' }, null]), [{ emoji: '👍', count: 2, mine: true }]);
  assert.deepEqual(toReactions('nope'), []);
  assert.equal(nextReaction('👍', '👍'), null);
  assert.equal(nextReaction('👍', '❤️'), '❤️');
  assert.equal(nextReaction(null, '🙏'), '🙏');
});

import { listTime, previewText } from './chatPresence';

test('the list shows a time today, Yesterday, or a date', () => {
  assert.equal(listTime(at(2026, 12, 11, 9, 5), now), '09:05');
  assert.equal(listTime(at(2026, 12, 10, 9, 5), now), 'Yesterday');
  assert.equal(listTime(at(2026, 11, 3, 9, 5), now), '3 Nov');
  assert.equal(listTime(null, now), '');
});

test('the preview says You: for your own last message', () => {
  assert.equal(previewText('Hi', 'me', 'me', 'Item'), 'You: Hi');
  assert.equal(previewText('Hi', 'them', 'me', 'Item'), 'Hi');
  assert.equal(previewText(null, null, 'me', 'Item'), 'Item');
});
