import { spacing } from '../theme';

// How many listing columns fit, and how wide each card is, in plain pixels. Explicit widths keep the cards from
// collapsing on web, and give two columns on a phone and more on a wide screen.
export function gridFor(screenWidth: number, gutter: number = spacing.lg, gap: number = spacing.md) {
  const width = Math.max(280, Math.min(screenWidth, 1200));
  const columns = width >= 960 ? 4 : width >= 640 ? 3 : 2;
  const cardWidth = Math.floor((width - gutter * 2 - gap * (columns - 1)) / columns);
  return { columns, cardWidth, gap, gutter, width };
}
