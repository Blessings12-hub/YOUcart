import Constants from 'expo-constants';
import { Platform } from 'react-native';

import { subscriptionToToken, urlBase64ToBytes, webPushSupport } from '../../domain/webPush';
import { registerPushToken, unregisterPushToken } from './api';

// Push needs the `expo-notifications` package and a development or production build with a
// project id; it does not work in Expo Go. The package is loaded only if it is installed, so the
// app still runs without it. UNTESTED on a real phone: check against Expo's notifications docs.
function loadModule(): any | null {
  try {
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    return require('expo-notifications');
  } catch {
    return null;
  }
}

let currentToken: string | null = null;

// Web app (the iPhone route): the browser's own push, with a service worker (public/sw.js) showing the alert.
async function enableWebPush(): Promise<'on' | 'denied' | 'unavailable' | 'needs-home-screen'> {
  try {
    const nav = navigator as Navigator & { standalone?: boolean };
    const support = webPushSupport({
      hasServiceWorker: 'serviceWorker' in nav,
      hasPushManager: typeof window !== 'undefined' && 'PushManager' in window,
      hasNotification: typeof Notification !== 'undefined',
      isIos: /iPad|iPhone|iPod/.test(nav.userAgent) || (nav.platform === 'MacIntel' && nav.maxTouchPoints > 1),
      standalone: nav.standalone === true || window.matchMedia?.('(display-mode: standalone)').matches === true,
    });
    if (support !== 'ok') return support === 'needs-home-screen' ? 'needs-home-screen' : 'unavailable';
    const key = process.env.EXPO_PUBLIC_VAPID_PUBLIC_KEY;
    if (!key) return 'unavailable';
    const permission = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
    if (permission !== 'granted') return 'denied';
    const reg = await nav.serviceWorker.ready;
    const sub =
      (await reg.pushManager.getSubscription()) ??
      (await reg.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: urlBase64ToBytes(key) as BufferSource }));
    const token = subscriptionToToken(sub.toJSON() as { endpoint?: string; keys?: { p256dh?: string; auth?: string } });
    if (!token) return 'unavailable';
    currentToken = token;
    await registerPushToken(token, 'web');
    return 'on';
  } catch {
    return 'unavailable';
  }
}

export async function enablePush(projectId?: string): Promise<'on' | 'denied' | 'unavailable' | 'needs-home-screen'> {
  if (Platform.OS === 'web') return enableWebPush();
  const N = loadModule();
  if (!N) return 'unavailable';
  try {
    let { status } = await N.getPermissionsAsync();
    if (status !== 'granted') status = (await N.requestPermissionsAsync()).status;
    if (status !== 'granted') return 'denied';
    // The project id appears in app.json (extra.eas.projectId) once the owner runs `eas init`.
    const id = projectId ?? (Constants.expoConfig?.extra as { eas?: { projectId?: string } } | undefined)?.eas?.projectId;
    if (!id) return 'unavailable';
    const res = await N.getExpoPushTokenAsync({ projectId: id });
    currentToken = res.data as string;
    await registerPushToken(currentToken, Platform.OS === 'ios' ? 'ios' : 'android');
    return 'on';
  } catch {
    return 'unavailable';
  }
}

// Call before signing out so the next person on this phone does not get this person's alerts.
export async function disablePushForThisPhone(): Promise<void> {
  if (!currentToken) return;
  const t = currentToken;
  currentToken = null;
  await unregisterPushToken(t).catch(() => undefined);
}

// When someone taps a push notification, hand its link to the router.
export function onNotificationTapped(open: (link: string | null) => void): () => void {
  const N = loadModule();
  if (!N) return () => undefined;
  const linkOf = (r: any) => {
    const link = r?.notification?.request?.content?.data?.link;
    return typeof link === 'string' ? link : null;
  };
  const sub = N.addNotificationResponseReceivedListener((r: any) => open(linkOf(r)));
  // The app was closed when the alert was tapped: that tap happened before the listener above existed, so ask for it.
  void Promise.resolve(N.getLastNotificationResponseAsync?.())
    .then((r: any) => { if (r) open(linkOf(r)); })
    .catch(() => undefined);
  return () => sub.remove();
}

// Show a banner when a notification arrives while the app is open. Call once when the app starts.
export function showPushWhileOpen(): void {
  const N = loadModule();
  if (!N || Platform.OS === 'web') return;
  try {
    N.setNotificationHandler({
      handleNotification: async () => ({ shouldPlaySound: false, shouldSetBadge: false, shouldShowBanner: true, shouldShowList: true }),
    });
  } catch {
    // Push is optional: never stop the app because of it.
  }
}
