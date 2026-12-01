// ID numbers: USR-000123 (every account), STF-000007 (staff), SLR-000045 (sellers), BIZ-000012 (businesses).
// The database hands them out and never changes or reuses one. This file only shapes them for the screens.

export type MemberKind = 'user' | 'staff' | 'seller' | 'business';
export type MemberId = { kind: MemberKind; code: string; name: string | null };

export const MEMBER_KIND_LABELS: Record<MemberKind, string> = {
  user: 'Account ID',
  staff: 'Staff ID',
  seller: 'Seller ID',
  business: 'Business ID',
};

const ORDER: MemberKind[] = ['user', 'staff', 'seller', 'business'];
const CODE_RE = /^(USR|STF|SLR|BIZ)-\d{6,}$/;

export function isMemberCode(text: string): boolean {
  return CODE_RE.test(text);
}

// Rows as the database returns them. Rows that do not look right are dropped instead of shown.
export function parseMemberIds(rows: unknown): MemberId[] {
  if (!Array.isArray(rows)) return [];
  const out: MemberId[] = [];
  for (const r of rows as Array<Record<string, unknown>>) {
    const kind = r?.kind;
    const code = r?.code;
    if (typeof code !== 'string' || !isMemberCode(code)) continue;
    if (kind !== 'user' && kind !== 'staff' && kind !== 'seller' && kind !== 'business') continue;
    out.push({ kind, code, name: typeof r.name === 'string' ? r.name : null });
  }
  return out.sort((a, b) => ORDER.indexOf(a.kind) - ORDER.indexOf(b.kind) || a.code.localeCompare(b.code));
}

// "Account ID" or, for a business, "Business ID · Sam Furniture".
export function idLabel(id: MemberId): string {
  return id.name ? `${MEMBER_KIND_LABELS[id.kind]} · ${id.name}` : MEMBER_KIND_LABELS[id.kind];
}

// The words shared or copied: easy to paste into a message to support.
export function idShareText(id: MemberId): string {
  return `${idLabel(id)}: ${id.code}`;
}
