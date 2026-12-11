// Plain rules for the chat screen: how "last seen" reads, which ticks a message shows, and who may delete what.
// Kept free of the screen so they can be tested.

export const REACTION_EMOJIS = ['👍', '❤️', '😂', '😮', '😢', '🙏'] as const;

export type Presence = { visible: boolean; online: boolean; lastSeenAt: string | null };

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const two = (n: number) => String(n).padStart(2, '0');

export function clockTime(iso: string | null | undefined): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  return `${two(d.getHours())}:${two(d.getMinutes())}`;
}

function startOfDay(d: Date): number {
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

// "today at 14:05", "yesterday at 14:05", "12 Nov at 14:05" (with the year when it is not this year).
export function dayAndTime(iso: string | null | undefined, now: Date = new Date()): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  const days = Math.round((startOfDay(now) - startOfDay(d)) / 86_400_000);
  const time = clockTime(iso);
  if (days <= 0) return `today at ${time}`;
  if (days === 1) return `yesterday at ${time}`;
  const date = `${d.getDate()} ${MONTHS[d.getMonth()]}${d.getFullYear() === now.getFullYear() ? '' : ` ${d.getFullYear()}`}`;
  return `${date} at ${time}`;
}

// The line under the chat title. Nothing when the person hides it, is hidden, or has never been seen.
export function presenceLabel(p: Presence | null, now: Date = new Date()): string {
  if (!p || !p.visible) return '';
  if (p.online) return 'Online';
  if (!p.lastSeenAt) return '';
  return `Last seen ${dayAndTime(p.lastSeenAt, now)}`;
}

export type Ticks = 'sending' | 'sent' | 'delivered' | 'seen';

// sent = one tick, delivered = two ticks (their app was online), seen = two coloured ticks.
export function ticksFor(m: { id: string; deliveredAt: string | null; readAt: string | null }): Ticks {
  if (m.id.startsWith('pending-')) return 'sending';
  if (m.readAt) return 'seen';
  if (m.deliveredAt) return 'delivered';
  return 'sent';
}

export function tickText(t: Ticks): string {
  if (t === 'sending') return '…';
  if (t === 'sent') return '✓';
  return '✓✓';
}

// "Message info": what happened and when.
export function infoLines(
  m: { createdAt: string; deliveredAt: string | null; readAt: string | null },
  now: Date = new Date(),
): { label: string; value: string }[] {
  return [
    { label: 'Sent', value: dayAndTime(m.createdAt, now) },
    { label: 'Delivered', value: m.deliveredAt ? dayAndTime(m.deliveredAt, now) : 'Not yet' },
    { label: 'Seen', value: m.readAt ? dayAndTime(m.readAt, now) : 'Not yet' },
  ];
}

export function canDeleteForEveryone(
  m: { createdAt: string; mine: boolean; deleted: boolean },
  windowMinutes: number,
  now: Date = new Date(),
): boolean {
  if (!m.mine || m.deleted) return false;
  const sent = new Date(m.createdAt).getTime();
  if (Number.isNaN(sent)) return false;
  return now.getTime() - sent <= windowMinutes * 60_000;
}

export type Reaction = { emoji: string; count: number; mine: boolean };

export function toReactions(raw: unknown): Reaction[] {
  if (!Array.isArray(raw)) return [];
  const out: Reaction[] = [];
  for (const r of raw) {
    if (!r || typeof r !== 'object') continue;
    const { emoji, count, mine } = r as { emoji?: unknown; count?: unknown; mine?: unknown };
    if (typeof emoji !== 'string' || !emoji) continue;
    out.push({ emoji, count: Math.max(1, Number(count) || 1), mine: mine === true });
  }
  return out;
}

// Tapping your own reaction removes it; tapping another emoji changes it.
export function nextReaction(current: string | null, tapped: string): string | null {
  return current === tapped ? null : tapped;
}

// Messages list: "14:05" today, "Yesterday", otherwise "3 Nov" (with the year when it is not this year).
export function listTime(iso: string | null | undefined, now: Date = new Date()): string {
  if (!iso) return '';
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return '';
  const days = Math.round((startOfDay(now) - startOfDay(d)) / 86_400_000);
  if (days <= 0) return clockTime(iso);
  if (days === 1) return 'Yesterday';
  return `${d.getDate()} ${MONTHS[d.getMonth()]}${d.getFullYear() === now.getFullYear() ? '' : ` ${d.getFullYear()}`}`;
}

// The grey line under a chat's name in the list. Falls back to the item title when nothing was said yet.
export function previewText(lastBody: string | null, lastSender: string | null, me: string | null, fallback: string): string {
  if (!lastBody) return fallback;
  return lastSender && lastSender === me ? `You: ${lastBody}` : lastBody;
}

// While someone is typing, a new "typing" signal keeps the label alive; 6 seconds without one and it goes away.
export const TYPING_SHOW_MS = 6000;
export const TYPING_SEND_EVERY_MS = 3000;
