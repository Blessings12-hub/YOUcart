import 'react-native-url-polyfill/auto';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { createClient } from '@supabase/supabase-js';
import { appEnvOf } from '../domain/appEnv';
import { thumbPathFor } from '../domain/photo';
import { Platform } from 'react-native';
import { DEFAULT_WEB_URL } from '../domain/share';
import { createResilientFetch } from './resilientFetch';
import { createRoutedFetch } from './routedFetch';

const url = process.env.EXPO_PUBLIC_SUPABASE_URL;
const anonKey = process.env.EXPO_PUBLIC_SUPABASE_ANON_KEY;

// Is this copy of the app the LIVE one or a TEST one? Set where the app is built. See docs/ENVIRONMENTS.md.
export const appEnv = appEnvOf(process.env.EXPO_PUBLIC_APP_ENV);
export const supabaseUrl = url ?? '';

// When the two settings are missing the app must not crash at start-up (on the web that is a blank white page). It starts,
// the root layout sees this flag and shows a clear "not set up" screen, and nothing tries to reach a database.
export const supabaseConfigured = Boolean(url && anonKey);

// Where the relay lives: this website on the web app, the main website in the Android app.
const siteOrigin = Platform.OS === 'web' && typeof window !== 'undefined' && window.location?.origin ? window.location.origin : DEFAULT_WEB_URL;
const routedFetch = createRoutedFetch(
  { directBase: (url ?? '').replace(/\/+$/, ''), proxyBase: url ? `${siteOrigin}/api/sb` : null, apiKey: anonKey ?? '' },
);

export const supabase = createClient(url || 'https://not-configured.invalid', anonKey || 'not-configured', {
  global: { fetch: createResilientFetch({}, routedFetch) },
  auth: {
    storage: AsyncStorage,
    autoRefreshToken: true,
    persistSession: true,
    detectSessionInUrl: false,
  },
});

// The small copy of a listing photo (see thumbPathFor); the full photo is the fallback for older listings.
export function listingThumbUrl(path: string): string {
  return supabase.storage.from('listing-images').getPublicUrl(thumbPathFor(path)).data.publicUrl;
}

export function listingImageUrl(path: string): string {
  return supabase.storage.from('listing-images').getPublicUrl(path).data.publicUrl;
}
