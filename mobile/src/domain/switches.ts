// Feature switches, fees, live tracking, ad campaigns and seller plans (migrations 0042 to 0044).
// Every one of these is OFF until the owner switches it on. The database refuses the action when it is off;
// the app also hides the screens, so people never see a button that cannot work.

export type FeatureKey =
  | 'payments.enabled'
  | 'delivery.live_tracking.enabled'
  | 'delivery.partner.enabled'
  | 'fees.commission.enabled'
  | 'fees.buyer_service.enabled'
  | 'promotion.enabled'
  | 'ads.campaigns.enabled'
  | 'plans.enabled'
  | 'auth.phone.enabled'
  | 'sms.verification.enabled'
  | 'delivery.department.enabled'
  | 'delivery.pricing.enabled'
  | 'delivery.settlement.enabled';

export const FEATURE_KEYS: FeatureKey[] = [
  'payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
  'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled', 'auth.phone.enabled',
  'sms.verification.enabled', 'delivery.department.enabled', 'delivery.pricing.enabled', 'delivery.settlement.enabled',
];

export type FeatureFlags = Record<FeatureKey, boolean>;

export const ALL_OFF: FeatureFlags = {
  'payments.enabled': false, 'delivery.live_tracking.enabled': false, 'delivery.partner.enabled': false,
  'fees.commission.enabled': false, 'fees.buyer_service.enabled': false, 'promotion.enabled': false,
  'ads.campaigns.enabled': false, 'plans.enabled': false, 'auth.phone.enabled': false,
  'sms.verification.enabled': false, 'delivery.department.enabled': false, 'delivery.pricing.enabled': false,
  'delivery.settlement.enabled': false,
};

// Anything missing, malformed or not exactly `true` is OFF. If in doubt, a feature stays hidden.
export function toFlags(raw: unknown): FeatureFlags {
  const out: FeatureFlags = { ...ALL_OFF };
  if (raw && typeof raw === 'object') {
    for (const key of FEATURE_KEYS) {
      if ((raw as Record<string, unknown>)[key] === true) out[key] = true;
    }
  }
  return out;
}

// One switch per province (migration 0095), for example 'region.copperbelt.enabled'.
export type RegionKey = `region.${string}.enabled`;
export const isRegionKey = (key: string): key is RegionKey => /^region\.[a-z_]+\.enabled$/.test(key);

export type SwitchRow = { key: FeatureKey | RegionKey; on: boolean; label: string; needs: string };

export function toSwitchRows(raw: unknown): SwitchRow[] {
  if (!Array.isArray(raw)) return [];
  const rows: SwitchRow[] = [];
  for (const r of raw) {
    if (!r || typeof r !== 'object') continue;
    const o = r as Record<string, unknown>;
    if (typeof o.key !== 'string' || !(FEATURE_KEYS.includes(o.key as FeatureKey) || isRegionKey(o.key))) continue;
    rows.push({ key: o.key as SwitchRow['key'], on: o.on === true, label: String(o.label ?? o.key), needs: String(o.needs ?? '') });
  }
  return rows;
}

export function reasonError(reason: string): string | null {
  return reason.trim().length >= 5 ? null : 'Say why you are changing this (at least 5 characters).';
}

// ---- Fees ----

export type BuyerQuote = { active: boolean; agreed: boolean; item: number; delivery: number; serviceFee: number; total: number };
export type SellerQuote = { active: boolean; agreed: boolean; item: number; commissionPct: number; commission: number; youKeep: number };

const num = (v: unknown): number => {
  const n = typeof v === 'number' ? v : Number(v);
  return Number.isFinite(n) ? n : 0;
};

export function toBuyerQuote(raw: unknown): BuyerQuote | null {
  if (!raw || typeof raw !== 'object') return null;
  const o = raw as Record<string, unknown>;
  if (!('service_fee_zmw' in o)) return null;
  return {
    active: o.active === true, agreed: o.agreed === true, item: num(o.item_zmw), delivery: num(o.delivery_fee_zmw),
    serviceFee: num(o.service_fee_zmw), total: num(o.total_zmw),
  };
}

export function toSellerQuote(raw: unknown): SellerQuote | null {
  if (!raw || typeof raw !== 'object') return null;
  const o = raw as Record<string, unknown>;
  if (!('commission_zmw' in o)) return null;
  return {
    active: o.active === true, agreed: o.agreed === true, item: num(o.item_zmw), commissionPct: num(o.commission_pct),
    commission: num(o.commission_zmw), youKeep: num(o.you_keep_zmw),
  };
}

export type MyFees = {
  owed: number; paid: number; blocked: boolean; limit: number; overdueDays: number; oldestDays: number; payInstructions: string;
  entries: { id: string; kind: string; amount: number; status: string; note: string | null; createdAt: string }[];
};

export const FEE_KIND_LABELS: Record<string, string> = {
  commission: 'Commission', buyer_fee: 'Service fee', promotion: 'Promotion', campaign: 'Advertising campaign', plan: 'Seller plan',
  verification: 'Verification', storefront: 'Shop page',
};

export function toMyFees(raw: unknown): MyFees {
  const o = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  const list = Array.isArray(o.entries) ? o.entries : [];
  return {
    owed: num(o.owed_zmw), paid: num(o.paid_zmw),
    blocked: o.blocked === true, limit: num(o.limit_zmw), overdueDays: num(o.overdue_days), oldestDays: num(o.oldest_days),
    payInstructions: typeof o.pay_instructions === 'string' ? o.pay_instructions : '',
    entries: list.map((e) => {
      const x = e as Record<string, unknown>;
      return { id: String(x.id), kind: String(x.kind), amount: num(x.amount_zmw), status: String(x.status), note: x.note ? String(x.note) : null, createdAt: String(x.created_at) };
    }),
  };
}

// Allowed range for a fee setting. Matches the limits in the database (fee_setting_set).
export const FEE_SETTING_LIMITS: Record<string, { label: string; max: number; unit: string }> = {
  'fees.commission.percent': { label: 'Seller commission', max: 10, unit: '%' },
  'fees.buyer_service.percent': { label: 'Buyer service fee', max: 15, unit: '%' },
  'fees.buyer_service.min_zmw': { label: 'Smallest buyer fee', max: 1000, unit: 'K' },
  'fees.buyer_service.max_zmw': { label: 'Largest buyer fee', max: 1000, unit: 'K' },
  'promotion.price_zmw_7_days': { label: 'Promotion price for 7 days', max: 10000, unit: 'K' },
  'fees.debt_limit.zmw': { label: 'Unpaid fees limit (0 = no limit)', max: 100000, unit: 'K' },
  'fees.debt_overdue_days': { label: 'Days a fee may stay unpaid (0 = no limit)', max: 365, unit: 'days' },
};

// What a seller sees on My fees: entries grouped by month, newest month first, with what is still owed that month.
export type FeeMonth = { key: string; label: string; owed: number; paid: number; entries: MyFees['entries'] };

const MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];

export function feeMonths(entries: MyFees['entries']): FeeMonth[] {
  const byMonth = new Map<string, FeeMonth>();
  for (const e of entries) {
    const d = new Date(e.createdAt);
    if (Number.isNaN(d.getTime())) continue;
    const key = `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}`;
    let m = byMonth.get(key);
    if (!m) { m = { key, label: `${MONTHS[d.getUTCMonth()]} ${d.getUTCFullYear()}`, owed: 0, paid: 0, entries: [] }; byMonth.set(key, m); }
    m.entries.push(e);
    if (e.status === 'accrued') m.owed += e.amount;
    if (e.status === 'collected') m.paid += e.amount;
  }
  return [...byMonth.values()].sort((a, b) => (a.key < b.key ? 1 : -1));
}

// One plain sentence about the limit, or null when the seller is fine.
export function feeWarning(f: MyFees): string | null {
  if (f.blocked) return `You owe YOUcart K${f.owed.toFixed(2)}. Pay it to post new listings again. Your current listings stay live.`;
  if (f.owed <= 0) return null;
  if (f.limit > 0 && f.owed >= f.limit * 0.8) return `You owe K${f.owed.toFixed(2)}. New listings pause at K${f.limit.toFixed(0)}.`;
  if (f.overdueDays > 0 && f.oldestDays >= f.overdueDays - 7) return `A fee has been unpaid for ${f.oldestDays} days. New listings pause after ${f.overdueDays} days.`;
  return null;
}

export function parseFeeValue(key: string, text: string): { value: number } | { error: string } {
  const lim = FEE_SETTING_LIMITS[key];
  if (!lim) return { error: 'That setting cannot be changed here.' };
  const cleaned = text.trim().replace(',', '.');
  if (!/^\d+(\.\d{1,2})?$/.test(cleaned)) return { error: 'Type a number such as 4 or 2.5.' };
  const value = Number(cleaned);
  if (value > lim.max) return { error: `The most allowed is ${lim.max}.` };
  return { value };
}

// ---- Live tracking ----

export type TrackView =
  | { enabled: false }
  | { enabled: true; active: false }
  | {
      enabled: true; active: true; status: string; riderName: string | null;
      last: { lat: number; lng: number; at: string } | null; stale: boolean; eta: string | null; etaSource: string | null;
      trail: { lat: number; lng: number }[];
    };

export function toTrackView(raw: unknown): TrackView {
  if (!raw || typeof raw !== 'object') return { enabled: false };
  const o = raw as Record<string, unknown>;
  if (o.enabled !== true) return { enabled: false };
  if (o.active !== true) return { enabled: true, active: false };
  const l = o.last as Record<string, unknown> | null | undefined;
  const last = l && Number.isFinite(Number(l.lat)) && Number.isFinite(Number(l.lng)) ? { lat: Number(l.lat), lng: Number(l.lng), at: String(l.at) } : null;
  const trail = Array.isArray(o.trail) ? o.trail.map((p) => ({ lat: Number((p as Record<string, unknown>).lat), lng: Number((p as Record<string, unknown>).lng) })) : [];
  return {
    enabled: true, active: true, status: String(o.status ?? ''), riderName: o.rider_name ? String(o.rider_name) : null,
    last, stale: o.stale === true, eta: o.eta ? String(o.eta) : null, etaSource: o.eta_source ? String(o.eta_source) : null, trail,
  };
}

// A box around Zambia. Same limits as the database, so the phone does not send points the server will refuse.
export function isInZambia(lat: number, lng: number): boolean {
  return Number.isFinite(lat) && Number.isFinite(lng) && lat >= -18.5 && lat <= -7.9 && lng >= 21.5 && lng <= 34.0;
}

export function mapsLink(lat: number, lng: number): string {
  return `https://www.google.com/maps/search/?api=1&query=${lat.toFixed(5)},${lng.toFixed(5)}`;
}

export function secondsAgoText(at: string, now: number = Date.now()): string {
  const secs = Math.max(0, Math.round((now - new Date(at).getTime()) / 1000));
  if (!Number.isFinite(secs)) return '';
  if (secs < 60) return 'just now';
  const mins = Math.round(secs / 60);
  if (mins < 60) return `${mins} min ago`;
  return `${Math.round(mins / 60)} h ago`;
}

// The ETA is always called an estimate, and says who gave it.
export function etaText(eta: string | null, source: string | null, now: number = Date.now()): string | null {
  if (!eta) return null;
  const mins = Math.round((new Date(eta).getTime() - now) / 60000);
  if (!Number.isFinite(mins)) return null;
  const who = source === 'provider' ? 'the delivery partner' : 'a route estimate';
  if (mins <= 1) return `Arriving about now (estimate from ${who})`;
  return `About ${mins} min away (estimate from ${who})`;
}

// ---- Ad campaigns and seller plans ----

export const CAMPAIGN_DAYS = [7, 14, 30] as const;

export type Campaign = { id: string; title: string; brief: string; days: number; status: string; quote: number | null; staffNote: string | null; endsAt: string | null };

export const CAMPAIGN_STATUS: Record<string, string> = {
  requested: 'Waiting for a price from the YOUcart team', quoted: 'Price ready: accept or decline', accepted: 'Accepted: waiting for payment and start',
  active: 'Running', finished: 'Finished', rejected: 'Not accepted', cancelled: 'Cancelled',
};

export function toCampaigns(raw: unknown): Campaign[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((r) => {
    const o = r as Record<string, unknown>;
    return {
      id: String(o.id), title: String(o.title ?? ''), brief: String(o.brief ?? ''), days: num(o.days), status: String(o.status ?? ''),
      quote: o.quote_zmw === null || o.quote_zmw === undefined ? null : num(o.quote_zmw), staffNote: o.staff_note ? String(o.staff_note) : null,
      endsAt: o.ends_at ? String(o.ends_at) : null,
    };
  });
}

export function campaignError(title: string, brief: string): string | null {
  if (title.trim().length < 3 || title.trim().length > 80) return 'Give the campaign a short title (3 to 80 characters).';
  if (brief.trim().length < 10 || brief.trim().length > 1000) return 'Say what you want advertised (10 to 1000 characters).';
  return null;
}

export type Plan = { code: string; name: string; pricePerMonth: number; perks: string[] };
export type MyPlan = { id: string; name: string; months: number; price: number; status: string; endsAt: string | null; note: string | null };

export function toPlans(raw: unknown): Plan[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((r) => {
    const o = r as Record<string, unknown>;
    return { code: String(o.code), name: String(o.name ?? ''), pricePerMonth: num(o.price_zmw_month), perks: Array.isArray(o.perks) ? o.perks.map(String) : [] };
  });
}

export function toMyPlans(raw: unknown): MyPlan[] {
  if (!Array.isArray(raw)) return [];
  return raw.map((r) => {
    const o = r as Record<string, unknown>;
    return { id: String(o.id), name: String(o.name ?? ''), months: num(o.months), price: num(o.price_zmw), status: String(o.status ?? ''), endsAt: o.ends_at ? String(o.ends_at) : null, note: o.decision_note ? String(o.decision_note) : null };
  });
}

export function planTotal(plan: Plan, months: number): number {
  return Math.round(plan.pricePerMonth * months * 100) / 100;
}
