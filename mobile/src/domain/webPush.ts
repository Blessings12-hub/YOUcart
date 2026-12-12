// Helpers for push alerts in the web app (the iPhone route: Safari, Add to Home Screen, then Turn on push).
// Pure functions only, so they can be tested without a browser.

// The browser wants the public key as bytes; we keep it as text in settings.
export function urlBase64ToBytes(value: string): Uint8Array {
  const padded = value + '='.repeat((4 - (value.length % 4)) % 4);
  const base64 = padded.replace(/-/g, '+').replace(/_/g, '/');
  const raw = atob(base64);
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) out[i] = raw.charCodeAt(i);
  return out;
}

// A browser subscription is stored as text that starts with "{" (phone tokens start with "ExponentPushToken").
export function isWebPushToken(token: string): boolean {
  if (!token.startsWith('{')) return false;
  try {
    const s = JSON.parse(token);
    return typeof s?.endpoint === 'string' && s.endpoint.startsWith('https://') && typeof s?.keys?.p256dh === 'string' && typeof s?.keys?.auth === 'string';
  } catch {
    return false;
  }
}

// Keep only what is needed to send a push, so the stored text stays short.
export function subscriptionToToken(sub: { endpoint?: string; keys?: { p256dh?: string; auth?: string } }): string | null {
  const token = JSON.stringify({ endpoint: sub.endpoint, keys: { p256dh: sub.keys?.p256dh, auth: sub.keys?.auth } });
  return isWebPushToken(token) ? token : null;
}

export type WebPushSupport = 'ok' | 'needs-home-screen' | 'unsupported';

// On iPhone, web push only works once the site has been added to the Home Screen (iOS 16.4 or newer).
export function webPushSupport(env: { hasServiceWorker: boolean; hasPushManager: boolean; hasNotification: boolean; isIos: boolean; standalone: boolean }): WebPushSupport {
  if (env.isIos && !env.standalone) return 'needs-home-screen';
  if (!env.hasServiceWorker || !env.hasPushManager || !env.hasNotification) return 'unsupported';
  return 'ok';
}
