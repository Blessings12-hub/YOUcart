import { useEffect, useState } from 'react';
import { AppState } from 'react-native';

import { toCounts, type UnreadCounts } from '../../domain/unread';
import { supabase } from '../../lib/supabase';
import { onUserChange } from '../../lib/userScope';

// How many messages are waiting, in total and per chat. Kept in one place so the Messages tab badge and the list agree.
const EMPTY: UnreadCounts = { total: 0, byChat: {} };

let counts: UnreadCounts = EMPTY;
const listeners = new Set<(c: UnreadCounts) => void>();
const publish = () => listeners.forEach((l) => l(counts));

let asking = 0;
export async function refreshUnread(): Promise<void> {
  const ticket = ++asking;
  const { data, error } = await supabase.rpc('unread_message_counts');
  if (error || ticket !== asking) return; // a failed check keeps the last number; a stale answer is ignored
  counts = toCounts(data as { conversation_id: string; unread: number }[] | null);
  publish();
}

// Another person signed in (or out): the old number must go at once.
onUserChange(() => { asking++; counts = EMPTY; publish(); });

// Used by the tab bar: checks when the app opens, when it comes back to the front and every minute while open.
export function useUnreadWatcher(signedIn: boolean) {
  useEffect(() => {
    if (!signedIn) return undefined;
    void refreshUnread();
    const timer = setInterval(() => void refreshUnread(), 60_000);
    const sub = AppState.addEventListener('change', (s) => { if (s === 'active') void refreshUnread(); });
    return () => { clearInterval(timer); sub.remove(); };
  }, [signedIn]);
}

export function useUnread(): UnreadCounts {
  const [state, setState] = useState<UnreadCounts>(counts);
  useEffect(() => {
    listeners.add(setState);
    setState(counts);
    return () => { listeners.delete(setState); };
  }, []);
  return state;
}

// Tells the server "this person's app is open" every 45 seconds, and when the app comes back to the front. That is what
// makes someone show as Online and turns their waiting messages into "delivered".
export function usePresenceHeartbeat(signedIn: boolean) {
  useEffect(() => {
    if (!signedIn) return undefined;
    const ping = () => { void supabase.rpc('presence_ping').then(() => undefined, () => undefined); };
    ping();
    const timer = setInterval(() => { if (AppState.currentState === 'active') ping(); }, 45_000);
    const sub = AppState.addEventListener('change', (s) => { if (s === 'active') ping(); });
    return () => { clearInterval(timer); sub.remove(); };
  }, [signedIn]);
}
