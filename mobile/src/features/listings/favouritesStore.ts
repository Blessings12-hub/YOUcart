import { useSyncExternalStore } from 'react';

import { fetchFavouriteIds, setFavourite } from './api';

// The ids of the listings the signed-in person has saved, kept in memory so every card can show its heart.
let ids: ReadonlySet<string> = new Set();
let loadedFor: string | null = null;
const listeners = new Set<() => void>();
const emit = () => listeners.forEach((l) => l());

export async function loadFavourites(userId: string | null): Promise<void> {
  if (!userId) {
    loadedFor = null;
    if (ids.size) { ids = new Set(); emit(); }
    return;
  }
  if (loadedFor === userId) return;
  loadedFor = userId;
  try {
    ids = new Set(await fetchFavouriteIds());
    emit();
  } catch {
    loadedFor = null; // try again next time
  }
}

// Saves or removes one listing. The heart changes straight away and goes back if the server says no.
export async function toggleFavourite(id: string): Promise<void> {
  const saved = !ids.has(id);
  const next = new Set(ids);
  if (saved) next.add(id); else next.delete(id);
  ids = next;
  emit();
  try {
    await setFavourite(id, saved);
  } catch {
    const back = new Set(ids);
    if (saved) back.delete(id); else back.add(id);
    ids = back;
    emit();
    throw new Error('Could not save this. Check your connection and try again.');
  }
}

export function useFavouriteIds(): ReadonlySet<string> {
  return useSyncExternalStore((cb) => { listeners.add(cb); return () => { listeners.delete(cb); }; }, () => ids, () => ids);
}
