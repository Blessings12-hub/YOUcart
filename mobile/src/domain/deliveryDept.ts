// Plain helpers for the delivery department screens (no network, easy to test).

export const JOB_STATUS_LABELS: Record<string, string> = {
  unassigned: 'Waiting for a company',
  claimed: 'Waiting for a driver',
  offered: 'Offered to a driver',
  accepted: 'Driver on the way to collect',
  collected: 'Collected',
  in_transit: 'On the way to you',
  delivered: 'Delivered',
  failed: 'Could not be delivered',
  cancelled: 'Cancelled',
};

export function jobStatusLabel(status: string): string {
  return JOB_STATUS_LABELS[status] ?? status;
}

export const FAIL_REASONS = [
  { key: 'buyer_unavailable', label: 'Buyer not available', afterCollection: true },
  { key: 'wrong_address', label: 'Address is wrong', afterCollection: true },
  { key: 'refused', label: 'Buyer refused it', afterCollection: true },
  { key: 'item_damaged', label: 'Package is damaged', afterCollection: true },
  { key: 'seller_unavailable', label: 'Seller not available', afterCollection: false },
  { key: 'other', label: 'Something else', afterCollection: false },
] as const;

// Reasons that make sense for the job's current step.
export function failReasonsFor(status: string) {
  const collected = status === 'collected' || status === 'in_transit';
  return FAIL_REASONS.filter((r) => (collected ? r.key !== 'seller_unavailable' : r.key === 'seller_unavailable' || r.key === 'other'));
}

export const PROBLEM_KINDS = [
  { key: 'not_received', label: 'I did not receive it' },
  { key: 'item_damaged', label: 'It arrived damaged' },
  { key: 'wrong_address', label: 'It went to the wrong place' },
  { key: 'other', label: 'Something else' },
] as const;

// A code is six digits. Spaces and dashes are ignored so a code can be typed or pasted the way it was read out.
export function cleanCode(text: string): string {
  return text.replace(/\D/g, '').slice(0, 6);
}
export function codeReady(text: string): boolean {
  return cleanCode(text).length === 6;
}

export function codeMessage(r: { ok: boolean; reason?: string; triesLeft?: number }): string {
  if (r.ok) return 'Code accepted.';
  if (typeof r.triesLeft === 'number') return `${r.reason ?? 'That code is not right.'} ${r.triesLeft} ${r.triesLeft === 1 ? 'try' : 'tries'} left.`;
  return r.reason ?? 'That code did not work.';
}

// Which buttons the driver sees for a job in each step. The server still checks everything.
export function driverActions(status: string): ('accept' | 'reject' | 'collect' | 'start' | 'deliver' | 'fail')[] {
  switch (status) {
    case 'offered': return ['accept', 'reject'];
    case 'accepted': return ['collect', 'fail'];
    case 'collected': return ['start', 'fail'];
    case 'in_transit': return ['deliver', 'fail'];
    default: return [];
  }
}

export const VEHICLES = ['bicycle', 'motorbike', 'car', 'van', 'truck'] as const;
export type Vehicle = (typeof VEHICLES)[number];

export type Row = Record<string, unknown>;
export function str(v: unknown, fallback = ''): string { return typeof v === 'string' ? v : v == null ? fallback : String(v); }
export function num(v: unknown): number { const n = Number(v); return Number.isFinite(n) ? n : 0; }
export function rows(v: unknown): Row[] { return Array.isArray(v) ? (v as Row[]) : []; }
