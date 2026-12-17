import { Platform } from 'react-native';

import { getFlag, setFlag } from '../../lib/flags';
import { enablePush } from './push';

// Ask once, per person and per phone, to turn push notifications on. The answer is remembered whatever it is, so a person who
// says no is never asked again (they can still turn it on in Notification settings). Phones show their own permission box.
// On the web, browsers only allow that box after a tap, so there it waits for the person's first tap.
const key = (userId: string) => `push.asked.${userId}`;
const askedNow = new Set<string>();

async function askOnce(userId: string): Promise<void> {
  if (askedNow.has(userId)) return;
  askedNow.add(userId);
  const before = await getFlag(key(userId));
  if (before !== false) return; // already asked, or the phone could not read its notes: stay quiet
  await setFlag(key(userId), true);
  await enablePush();
}

// Returns a function that stops waiting (web) or does nothing (phone).
export function askForPushOnFirstOpen(userId: string): () => void {
  if (Platform.OS !== 'web') {
    void askOnce(userId).catch(() => undefined);
    return () => undefined;
  }
  if (typeof window === 'undefined') return () => undefined;
  const go = () => { void askOnce(userId).catch(() => undefined); };
  window.addEventListener('pointerdown', go, { once: true });
  return () => window.removeEventListener('pointerdown', go);
}
