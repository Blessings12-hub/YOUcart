export type UnreadCounts = { total: number; byChat: Record<string, number> };

export function toCounts(rows: { conversation_id: string; unread: number | string }[] | null): UnreadCounts {
  const byChat: Record<string, number> = {};
  let total = 0;
  for (const r of rows ?? []) {
    const n = Number(r.unread);
    if (!Number.isFinite(n) || n <= 0) continue;
    byChat[r.conversation_id] = n;
    total += n;
  }
  return { total, byChat };
}

export function badgeText(total: number): string | undefined {
  return total > 0 ? (total > 99 ? '99+' : String(total)) : undefined;
}

