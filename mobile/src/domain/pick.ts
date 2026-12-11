// A long list of choices (61 areas, 26 categories) is hard to scan. Show a few, let people search, and always keep what they picked in view.
export type PickItem<Id extends string | number = string | number> = { id: Id; label: string };

export function pickVisible<Id extends string | number>(
  items: PickItem<Id>[],
  query: string,
  selected: Id[],
  limit: number,
  showAll: boolean,
): { visible: PickItem<Id>[]; hidden: number } {
  const q = query.trim().toLowerCase();
  const matches = q ? items.filter((i) => i.label.toLowerCase().includes(q)) : items;
  if (q || showAll || matches.length <= limit) return { visible: matches, hidden: 0 };
  const chosen = matches.filter((i) => selected.includes(i.id));
  const rest = matches.filter((i) => !selected.includes(i.id)).slice(0, Math.max(0, limit - chosen.length));
  const visible = [...chosen, ...rest];
  return { visible, hidden: matches.length - visible.length };
}
