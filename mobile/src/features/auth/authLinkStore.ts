import { Platform } from 'react-native';
import { useSyncExternalStore } from 'react';

import { parseAuthLink } from '../../domain/authLink';

// Shared between the code that reads an email link and the "choose a new password" screen,
// so the screen can wait instead of flashing "link expired" while the link is still being read.
type State = { pending: boolean; problem: string | null };

const opensWithLink = Platform.OS === 'web' && typeof window !== 'undefined' && parseAuthLink(window.location.href).status !== 'none';
let state: State = { pending: opensWithLink, problem: null };
const listeners = new Set<() => void>();

export function setAuthLinkState(next: Partial<State>) {
  state = { ...state, ...next };
  listeners.forEach((l) => l());
}

export function useAuthLinkState(): State {
  return useSyncExternalStore(
    (l) => { listeners.add(l); return () => { listeners.delete(l); }; },
    () => state,
    () => state,
  );
}
