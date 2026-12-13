// A small diary of how long the app's own requests take, so slow starts can be explained with real numbers.
// It keeps the last 80 entries in memory only (nothing is saved or sent anywhere). Addresses are logged without
// their question-mark part, so no search words, tokens or ids ever appear here.
export type SpeedEntry = { at: number; label: string; ms: number | null; note: string };

const startedAt = Date.now();
const entries: SpeedEntry[] = [];
const LIMIT = 80;

export function speedMark(label: string, ms: number | null = null, note = ''): void {
  entries.push({ at: Date.now() - startedAt, label, ms, note });
  if (entries.length > LIMIT) entries.shift();
}

export function speedEntries(): SpeedEntry[] {
  return [...entries];
}

export function speedPathOf(url: string): string {
  try {
    const u = new URL(url);
    return u.pathname.replace(/[0-9a-f]{8}-[0-9a-f-]{27}/gi, ':id');
  } catch {
    return 'request';
  }
}

export function formatEntry(e: SpeedEntry): string {
  const when = `${(e.at / 1000).toFixed(1)}s`;
  const took = e.ms === null ? '' : ` took ${(e.ms / 1000).toFixed(1)}s`;
  return `${when}  ${e.label}${took}${e.note ? `  (${e.note})` : ''}`;
}
