import { useEffect } from 'react';
import { Linking, Platform } from 'react-native';
import { useRouter } from 'expo-router';

import { authLinkProblemText, parseAuthLink } from '../../domain/authLink';
import { supabase } from '../../lib/supabase';
import { setAuthLinkState } from './authLinkStore';

// Links already used in this run. A refresh token works once, so the same link must not be used twice.
const used = new Set<string>();

function cleanAddressBar() {
  // The tokens in the address must not stay in the browser history.
  if (Platform.OS === 'web' && typeof window !== 'undefined') window.history.replaceState(null, '', window.location.pathname);
}

// Reads the links in the emails Supabase sends (reset password, confirm email, change email) and signs the person in with them.
// A reset link then opens the "choose a new password" screen.
export function useAuthLinks() {
  const router = useRouter();
  useEffect(() => {
    let alive = true;
    async function handle(url: string | null) {
      const link = parseAuthLink(url);
      if (link.status === 'none') {
        setAuthLinkState({ pending: false });
        return;
      }
      const key = url as string;
      if (used.has(key)) return;
      used.add(key);
      if (link.status === 'error') {
        cleanAddressBar();
        setAuthLinkState({ pending: false, problem: authLinkProblemText(link.code) });
        if (alive) router.replace('/reset-password');
        return;
      }
      setAuthLinkState({ pending: true, problem: null });
      const { error } = await supabase.auth.setSession({ access_token: link.accessToken, refresh_token: link.refreshToken });
      cleanAddressBar();
      if (error) {
        setAuthLinkState({ pending: false, problem: authLinkProblemText('expired') });
        if (alive) router.replace('/reset-password');
        return;
      }
      setAuthLinkState({ pending: false, problem: null });
      if (alive) router.replace(link.kind === 'recovery' ? '/reset-password' : '/');
    }
    void Linking.getInitialURL().then(handle).catch(() => setAuthLinkState({ pending: false }));
    const sub = Linking.addEventListener('url', (e) => { void handle(e.url); });
    return () => { alive = false; sub.remove(); };
  }, [router]);
}
