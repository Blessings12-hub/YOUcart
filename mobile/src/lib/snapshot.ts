import AsyncStorage from '@react-native-async-storage/async-storage';

// "Show what we had last time, then refresh." Screens save their last result on the phone. The next time the screen opens it
// shows that at once (no spinner, no waiting for a slow connection) and updates it when fresh data arrives.
// A snapshot is only a convenience: if it is missing, old or unreadable, the screen simply loads as before.

type Stored<T> = { at: number; v: T };

export type SnapshotStore = {
  getItem(key: string): Promise<string | null>;
  setItem(key: string, value: string): Promise<void>;
};

const PREFIX = 'youcart.snapshot.v1.';

export function isFresh(savedAt: number, now: number, maxAgeMs: number): boolean {
  return Number.isFinite(savedAt) && savedAt <= now + 60_000 && now - savedAt <= maxAgeMs;
}

export async function readSnapshot<T>(key: string, maxAgeMs: number, store: SnapshotStore = AsyncStorage, now: number = Date.now()): Promise<T | null> {
  try {
    const raw = await store.getItem(PREFIX + key);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Stored<T>;
    return parsed && isFresh(parsed.at, now, maxAgeMs) ? parsed.v : null;
  } catch {
    return null;
  }
}

export async function writeSnapshot<T>(key: string, value: T, store: SnapshotStore = AsyncStorage, now: number = Date.now()): Promise<void> {
  try {
    await store.setItem(PREFIX + key, JSON.stringify({ at: now, v: value } satisfies Stored<T>));
  } catch {
    // Storage full or blocked: not a problem, the next open just loads normally.
  }
}

export const MINUTE = 60_000;
export const HOUR = 60 * MINUTE;
export const DAY = 24 * HOUR;

// Saved copies can hold a person's name and orders, so they are wiped when that person signs out.
export async function clearSnapshots(): Promise<void> {
  try {
    const keys = (await AsyncStorage.getAllKeys()).filter((k) => k.startsWith(PREFIX));
    if (keys.length > 0) await AsyncStorage.multiRemove(keys);
  } catch {
    // Nothing to do: the copies are only a convenience.
  }
}
