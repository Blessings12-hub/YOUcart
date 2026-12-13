
import type { Session } from '@supabase/supabase-js';
import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from 'react';
import { AppState } from 'react-native';

import { speedMark } from '../lib/speedLog';
import { clearSnapshots } from '../lib/snapshot';
import { supabase } from '../lib/supabase';
import { clearSellingAccess } from '../features/seller/status';
import { clear as clearCompare } from '../features/comparison/store';
import { onUserChange, setActiveUser } from '../lib/userScope';
import '../features/cart/store';

type AuthState = {
  session: Session | null;
  userId: string | null;
  loading: boolean;
};

const AuthContext = createContext<AuthState>({
  session: null,
  userId: null,
  loading: true,
});

onUserChange(() => { clearSellingAccess(); clearCompare(); });

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSession] = useState<Session | null>(null);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let mounted = true;

    // Initialize the existing authentication session.
    async function initializeAuth() {
      try {
        const checkStart = Date.now();
        const { data, error } = await supabase.auth.getSession();
        speedMark('Sign-in check', Date.now() - checkStart, data.session ? 'signed in' : 'signed out');

        if (error) {
          throw error;
        }

        if (mounted) {
          setSession(data.session);
        }
      } catch (error) {
        console.error('Authentication initialization failed:', error);

        if (mounted) {
          setSession(null);
        }
      } finally {
        if (mounted) {
          setLoading(false);
        }
      }
    }

    initializeAuth();

    // Listen for authentication changes.
    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((event, nextSession) => {
      // Saved copies of someone's screens must not stay on the phone after they sign out.
      if (event === 'SIGNED_OUT') void clearSnapshots();
      if (mounted) {
        setSession(nextSession);
      }
    });

    // Refresh authentication tokens only while the app is active.
    const appStateSubscription = AppState.addEventListener(
      'change',
      (state) => {
        if (state === 'active') {
          supabase.auth.startAutoRefresh();
        } else {
          supabase.auth.stopAutoRefresh();
        }
      },
    );

    return () => {
      mounted = false;
      subscription.unsubscribe();
      appStateSubscription.remove();
    };
  }, []);

  // When a different person signs in (or the person signs out), everything remembered for the previous person is dropped.
  const activeId = session?.user.id ?? null;
  useEffect(() => {
    if (loading) return;
    setActiveUser(activeId);
  }, [activeId, loading]);

  const value = useMemo<AuthState>(
    () => ({
      session,
      userId: session?.user.id ?? null,
      loading,
    }),
    [session, loading],
  );

  return (
    <AuthContext.Provider value={value}>
      {children}
    </AuthContext.Provider>
  );
}

export function useAuth(): AuthState {
  return useContext(AuthContext);
}
