// Home can have five shelves of listings (Promoted, Featured, Recommended, Trending, Recently viewed). Five at once
// pushes the real listings far down a small phone screen, so at most three are shown. Empty shelves never count.
// When more than three have items, the ones nearer the top of this list win: sellers paid for Promoted, then what is
// personal to the person (Recommended, Recently viewed), then team picks and trends.
export type RailKey = 'promoted' | 'featured' | 'recommended' | 'trending' | 'recent';

export const RAIL_PRIORITY: RailKey[] = ['promoted', 'recommended', 'recent', 'featured', 'trending'];
export const MAX_RAILS = 3;

export function visibleRails(counts: Record<RailKey, number>, max: number = MAX_RAILS): Set<RailKey> {
  const shown = new Set<RailKey>();
  for (const key of RAIL_PRIORITY) {
    if (shown.size >= max) break;
    if ((counts[key] ?? 0) > 0) shown.add(key);
  }
  return shown;
}
