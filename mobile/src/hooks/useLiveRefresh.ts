import { useFocusEffect } from 'expo-router';
import { useCallback, useEffect, useRef } from 'react';
import { AppState } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { watchNotifications } from '../features/notifications/api';

/**
 * Keeps a screen fresh while the person is looking at it: runs `load` every few seconds while
 * the screen is open and the app is in front, and once more the moment the app comes back.
 * Used by every chat so new messages show up without leaving the page.
 *
 * It also reloads straight away when something new arrives for this person: an order moving on, a listing approved,
 * a ticket reply, a new item in a staff queue all create a notification, so the screen updates at once instead of
 * waiting for the next timer tick.
 */
export function useLiveRefresh(load: () => void | Promise<unknown>, everyMs = 4000) {
  const loadRef = useRef(load);
  loadRef.current = load;
  const { userId } = useAuth();

  useFocusEffect(
    useCallback(() => {
      let busy = false;
      const run = async () => {
        if (busy) return; // never stack requests on a slow connection
        busy = true;
        try { await loadRef.current(); } catch { /* the screen shows its own errors */ } finally { busy = false; }
      };
      const timer = setInterval(() => { if (AppState.currentState === 'active') void run(); }, everyMs);
      const sub = AppState.addEventListener('change', (s) => { if (s === 'active') void run(); });
      let soon: ReturnType<typeof setTimeout> | null = null;
      const stopWatching = userId
        ? watchNotifications(userId, () => { if (soon) clearTimeout(soon); soon = setTimeout(() => void run(), 400); })
        : () => undefined;
      return () => { clearInterval(timer); sub.remove(); stopWatching(); if (soon) clearTimeout(soon); };
    }, [everyMs, userId]),
  );
}
