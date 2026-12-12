// When the opening screen (logo, name and "Buy. Sell. Deliver.") may leave.
// It stays at least MIN_MS so the logo and name can be seen (short on purpose: waiting is not a feature), waits for the app to be ready, and never stays longer than MAX_MS
// (so a slow connection shows the normal loading state instead of a stuck splash).
export const SPLASH_MIN_MS = 1200;
export const SPLASH_MAX_MS = 4000;
export const SPLASH_TAGLINE = ['Buy.', 'Sell.', 'Deliver.'] as const;

export function splashFinished(elapsedMs: number, appReady: boolean): boolean {
  if (elapsedMs >= SPLASH_MAX_MS) return true;
  return appReady && elapsedMs >= SPLASH_MIN_MS;
}
