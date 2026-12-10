import * as Linking from 'expo-linking';
import { Platform } from 'react-native';

// Where an email link should land. On the web it is this same site (so TEST links open TEST, LIVE links open LIVE);
// on a phone it is the app's own address. The address must also be in Supabase, Authentication, URL Configuration, Redirect URLs.
export function authRedirectUrl(path: string): string {
  if (Platform.OS === 'web' && typeof window !== 'undefined') return `${window.location.origin}${path}`;
  return Linking.createURL(path);
}
