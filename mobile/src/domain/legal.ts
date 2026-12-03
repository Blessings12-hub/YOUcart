// Legal documents live in the database (public.legal_documents) so that every published version, its start date and who
// accepted it are on record. This file holds only the shapes and the small rules the app needs.

export type LegalSection = { title: string; points: string[] };

export type LegalType =
  | 'terms'
  | 'privacy'
  | 'seller_agreement'
  | 'business_agreement'
  | 'returns_refunds'
  | 'cancellation'
  | 'complaints_disputes'
  | 'prohibited_products'
  | 'delivery';

export type LegalDoc = {
  docType: LegalType;
  version: number;
  title: string;
  summary: string;
  effectiveFrom: string;
  isCurrent: boolean;
  changeNote: string | null;
  body: LegalSection[];
};

// The order they are listed in "Legal and policies".
export const LEGAL_ORDER: LegalType[] = [
  'terms', 'privacy', 'returns_refunds', 'cancellation', 'complaints_disputes', 'prohibited_products', 'delivery',
  'seller_agreement', 'business_agreement',
];

export function isLegalType(value: string | undefined): value is LegalType {
  return !!value && (LEGAL_ORDER as string[]).includes(value);
}

export function sortLegal<T extends { docType: string }>(items: T[]): T[] {
  const rank = (t: string) => { const i = (LEGAL_ORDER as string[]).indexOf(t); return i < 0 ? 99 : i; };
  return [...items].sort((a, b) => rank(a.docType) - rank(b.docType));
}

// Reads the database's JSON into sections, dropping anything malformed instead of crashing the screen.
export function parseSections(raw: unknown): LegalSection[] {
  if (!Array.isArray(raw)) return [];
  const out: LegalSection[] = [];
  for (const s of raw) {
    if (!s || typeof s !== 'object') continue;
    const title = (s as { title?: unknown }).title;
    const points = (s as { points?: unknown }).points;
    if (typeof title !== 'string' || !Array.isArray(points)) continue;
    const clean = points.filter((p): p is string => typeof p === 'string' && p.trim().length > 0);
    if (clean.length > 0) out.push({ title, points: clean });
  }
  return out;
}
