export type NotificationCategory = 'orders' | 'messages' | 'alerts' | 'listings' | 'business' | 'account' | 'staff';

export const CATEGORIES: { key: NotificationCategory; label: string; hint: string }[] = [
  { key: 'orders', label: 'Orders', hint: 'Requests, confirmations, deliveries and disputes' },
  { key: 'messages', label: 'Messages', hint: 'New chat messages' },
  { key: 'alerts', label: 'Saved search alerts', hint: 'New listings that match what you saved' },
  { key: 'listings', label: 'Your listings', hint: 'Review results and low stock' },
  { key: 'business', label: 'Business', hint: 'Team invitations and shop updates' },
  { key: 'account', label: 'Account and safety', hint: 'Verification and account changes. Always on.' },
  { key: 'staff', label: 'Staff', hint: 'New tickets, customer replies, reports, disputes, appeals, applications and birthdays. Shown only to staff.' },
];

export function categoryLabel(key: string): string {
  return CATEGORIES.find((c) => c.key === key)?.label ?? 'Other';
}

// Account notices cannot be switched off in the app or on the server.
export function canTurnOff(category: string): boolean {
  return category !== 'account';
}

// Only paths made of plain characters, and only screens the app really has, are opened from a notification.
// Anything else (a link from an old version, a bad value) falls back to the inbox.
const ID = '[A-Za-z0-9-]{1,64}';
const STAFF_ID = '[A-Za-z0-9-]{8,64}';

// Screens a notification may open. Staff screens are listed here only for single items; the screen itself still needs the
// staff role and two-factor to show anything.
const OPENABLE: RegExp[] = [
  new RegExp(`^/(order|listing|chat|dispute|seller|support|appeal)/${ID}$`),
  /^\/(orders|alerts|appeal|notifications|support|verify|verify\/seller|verify\/business|verify\/identity)$/,
  new RegExp(`^/business/manage/${ID}(/inventory|/orders|/team|/imports/${ID})?$`),
  /^\/business\/(invitations)$/,
  /^\/business\/[A-Za-z0-9-]{2,64}$/,
  new RegExp(`^/selling/listing/${ID}$`),
  /^\/selling\/listings$/,
  /^\/account\/(cases|listings|reviews)$/,
  /^\/(growth|fees)$/,
  new RegExp(`^/admin/(votes|birthdays)/${STAFF_ID}$`),
  new RegExp(`^/media/item/${STAFF_ID}$`),
  /^\/media\/requests$/,
  /^\/trust\/applications$/,
  new RegExp(`^/admin/case/${STAFF_ID}$`),
  // Staff alerts: each opens the exact ticket, report, dispute or application it is about.
  new RegExp(`^/helpdesk/ticket/${STAFF_ID}$`),
  new RegExp(`^/admin/(report|dispute)/${STAFF_ID}$`),
  /^\/admin\/(appeals|listings|reports|disputes)$/,
  new RegExp(`^/trust/(seller|business)-application/${STAFF_ID}$`),
];

// Links saved by older versions that pointed at a screen that does not exist.
const LEGACY: Record<string, string> = {
  '/promote/campaigns': '/growth',
  '/settings': '/growth',
};

export function routeForNotification(link: string | null | undefined): string | null {
  if (!link) return null;
  if (!/^\/[A-Za-z0-9/_.-]*$/.test(link) || link.includes('..') || link.includes('//')) return null;
  const target = LEGACY[link] ?? link;
  if (target === '/account') return '/(tabs)/account';
  return OPENABLE.some((re) => re.test(target)) ? target : null;
}

export function unreadLabel(count: number): string {
  if (count <= 0) return '';
  return count > 99 ? '99+' : String(count);
}

export function relativeTime(iso: string, now: Date = new Date()): string {
  const t = new Date(iso).getTime();
  if (Number.isNaN(t)) return '';
  const mins = Math.floor((now.getTime() - t) / 60000);
  if (mins < 1) return 'Just now';
  if (mins < 60) return `${mins} min ago`;
  const hours = Math.floor(mins / 60);
  if (hours < 24) return `${hours} h ago`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days} d ago`;
  return new Date(t).toISOString().slice(0, 10);
}
