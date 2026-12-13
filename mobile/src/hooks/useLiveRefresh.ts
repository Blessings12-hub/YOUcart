import { useFocusEffect } from 'expo-router';
import { useCallback, useEffect, useRef } from 'react';
import { AppState } from 'react-native';

/**
 * Keeps a screen fresh while the person is looking at it: runs `load` every few seconds while
 * the screen is open and the app is in front, and once more the moment the app comes back.
 * Used by every chat so new messages show up without leaving the page.
 */
export function useLiveRefresh(load: () => void | Promise<unknown>, everyMs = 4000) {
  const loadRef = useRef(load);
  loadRef.current = load;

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
      return () => { clearInterval(timer); sub.remove(); };
    }, [everyMs]),
  );
}
