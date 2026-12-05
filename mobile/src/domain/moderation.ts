// Listing review: what a moderator ticks, which reasons exist, how proof and checks are named.
// The database is what enforces every rule here; this file only decides what the screens show.

export const CHECKLIST_ITEMS: { key: ChecklistKey; label: string }[] = [
  { key: 'photos_real', label: 'The photos show the real item (not copied, not a catalogue picture)' },
  { key: 'title_matches', label: 'The title and details match the photos' },
  { key: 'price_realistic', label: 'The price is realistic for this item' },
  { key: 'category_right', label: 'It is in the right category' },
];
export type ChecklistKey = 'photos_real' | 'title_matches' | 'price_realistic' | 'category_right';
export type Checklist = Record<ChecklistKey, boolean>;

export const emptyChecklist = (): Checklist => ({ photos_real: false, title_matches: false, price_realistic: false, category_right: false });
export const allChecked = (c: Checklist): boolean => CHECKLIST_ITEMS.every((i) => c[i.key] === true);
export const missingChecks = (c: Checklist): string[] => CHECKLIST_ITEMS.filter((i) => !c[i.key]).map((i) => i.label);

export type ReviewDecision = 'approved' | 'changes_requested' | 'rejected';
export type Reason = { code: string; kind: 'reject' | 'changes'; label: string };

export function toReasons(raw: unknown): Reason[] {
  if (!Array.isArray(raw)) return [];
  return raw.flatMap((r) => {
    const o = r as Record<string, unknown>;
    if (typeof o.code !== 'string' || typeof o.label !== 'string' || (o.kind !== 'reject' && o.kind !== 'changes')) return [];
    return [{ code: o.code, kind: o.kind, label: o.label } as Reason];
  });
}

export const reasonsFor = (all: Reason[], decision: ReviewDecision): Reason[] =>
  decision === 'approved' ? [] : all.filter((r) => r.kind === (decision === 'rejected' ? 'reject' : 'changes'));

// "Other" reasons need a few words of explanation (the database asks for 10 letters).
export const reasonNeedsNote = (code: string | null): boolean => !!code && code.startsWith('other');

// What is still missing before the decision can be sent. Empty text means it can be sent.
export function reviewProblem(decision: ReviewDecision | null, checklist: Checklist, reason: string | null, note: string, flaggedPhotos: boolean): string {
  if (!decision) return 'Choose approve, needs changes or turn down.';
  if (decision === 'approved') {
    if (!allChecked(checklist)) return 'Tick every check before approving, or ask for changes instead.';
    if (flaggedPhotos && note.trim().length < 10) return 'A photo matches another listing. Write what you checked (at least 10 letters).';
    return '';
  }
  if (!reason) return 'Choose a reason from the list.';
  if (reasonNeedsNote(reason) && note.trim().length < 10) return 'Explain in a few words (at least 10 letters).';
  return '';
}

export type ProofKind = 'dated_note_photo' | 'serial_or_imei' | 'receipt_or_invoice';
export const PROOF_KINDS: { kind: ProofKind; label: string; sellerHelp: string }[] = [
  { kind: 'dated_note_photo', label: 'Photo with a dated note',
    sellerHelp: 'Take a new photo of the item next to a piece of paper with today\'s date and "YOUcart" written on it. Add it to this listing, then tell us here that you did.' },
  { kind: 'serial_or_imei', label: 'Serial number or IMEI',
    sellerHelp: 'Type the serial number (or the IMEI for a phone; dial *#06# to see it). We only use it to check the item.' },
  { kind: 'receipt_or_invoice', label: 'Receipt or invoice',
    sellerHelp: 'Type where and when you bought it and the receipt number. Do not type your bank or mobile money details.' },
];
export const proofLabel = (k: string): string => PROOF_KINDS.find((p) => p.kind === k)?.label ?? 'Proof';
export const proofHelp = (k: string): string => PROOF_KINDS.find((p) => p.kind === k)?.sellerHelp ?? '';

export function proofStatusLabel(status: string): string {
  switch (status) {
    case 'open': return 'Waiting for the seller';
    case 'submitted': return 'Answered - needs a decision';
    case 'accepted': return 'Accepted';
    case 'refused': return 'Not enough';
    case 'expired': return 'Not answered in time';
    default: return status;
  }
}
// Approving is blocked while proof is open or waiting for a decision.
export const proofBlocksApproval = (status: string | null | undefined): boolean => status === 'open' || status === 'submitted';

export const CHECK_METHODS: { key: 'call' | 'message'; label: string }[] = [{ key: 'call', label: 'Phone call' }, { key: 'message', label: 'Message' }];
export const CHECK_OUTCOMES: { key: 'confirmed' | 'not_confirmed' | 'no_answer' | 'declined'; label: string }[] = [
  { key: 'confirmed', label: 'Seller confirmed the item' },
  { key: 'not_confirmed', label: 'Could not confirm' },
  { key: 'no_answer', label: 'No answer' },
  { key: 'declined', label: 'Seller refused to answer' },
];
export const outcomeLabel = (k: string): string => CHECK_OUTCOMES.find((o) => o.key === k)?.label ?? k;

export type ReviewContext = {
  sellerLevel: string; sellerSince: string; completedSales: number; recentProblems: number; alwaysReview: boolean; trusted: boolean;
  matchingPhotos: { otherListing: string; otherTitle: string; otherSeller: string; status: string }[];
  checks: { method: string; outcome: string; note: string | null; at: string }[];
  proof: { id: string; kind: string; instructions: string | null; status: string; reply: string | null; expiresAt: string } | null;
  history: { decision: string; reason: string | null; note: string | null; at: string }[];
};

const num = (v: unknown): number => (typeof v === 'number' ? v : Number(v) || 0);
const str = (v: unknown): string => (typeof v === 'string' ? v : '');
const arr = (v: unknown): Record<string, unknown>[] => (Array.isArray(v) ? (v as Record<string, unknown>[]) : []);

export function toReviewContext(raw: unknown): ReviewContext {
  const o = (raw && typeof raw === 'object' ? raw : {}) as Record<string, unknown>;
  const p = o.proof && typeof o.proof === 'object' ? (o.proof as Record<string, unknown>) : null;
  return {
    sellerLevel: str(o.seller_level), sellerSince: str(o.seller_since), completedSales: num(o.completed_sales),
    recentProblems: num(o.recent_problems), alwaysReview: o.always_review === true, trusted: o.trusted === true,
    matchingPhotos: arr(o.matching_photos).map((m) => ({ otherListing: str(m.other_listing), otherTitle: str(m.other_title), otherSeller: str(m.other_seller), status: str(m.status) })),
    checks: arr(o.checks).map((c) => ({ method: str(c.method), outcome: str(c.outcome), note: c.note ? str(c.note) : null, at: str(c.at) })),
    proof: p ? { id: str(p.id), kind: str(p.kind), instructions: p.instructions ? str(p.instructions) : null, status: str(p.status), reply: p.seller_reply ?? p.reply ? str(p.seller_reply ?? p.reply) : null, expiresAt: str(p.expires_at) } : null,
    history: arr(o.history).map((h) => ({ decision: str(h.decision), reason: h.reason ? str(h.reason) : null, note: h.note ? str(h.note) : null, at: str(h.at) })),
  };
}

// One plain line about the seller for the top of the review card.
export function sellerLine(c: ReviewContext): string {
  const level = c.sellerLevel === 'identity_verified' ? 'ID verified' : c.sellerLevel === 'contact_verified' ? 'Contact verified only' : 'Not verified';
  const sales = c.completedSales === 1 ? '1 completed sale' : `${c.completedSales} completed sales`;
  const problems = c.recentProblems === 0 ? 'no confirmed problems in 90 days' : `${c.recentProblems} confirmed problem${c.recentProblems === 1 ? '' : 's'} in 90 days`;
  return `${level} · ${sales} · ${problems}`;
}

export const decisionLabel = (d: string): string =>
  d === 'approved' ? 'Approved' : d === 'changes_requested' ? 'Needs changes' : d === 'rejected' ? 'Turned down' : d;
