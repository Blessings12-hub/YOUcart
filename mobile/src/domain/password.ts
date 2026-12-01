// Sign-in safety helpers that run on the phone. They only help honest users and slow down casual guessing.
// The real protection (rate limits, leaked-password check) is switched on in Supabase, see docs/SECURITY_SETTINGS.md.

const COMMON = new Set([
  'password', 'password1', 'password12', 'password123', '12345678', '123456789', '1234567890', '11111111', '00000000', 'qwertyui',
  'qwerty123', 'iloveyou', 'abc12345', 'letmein1', 'welcome1', 'admin123', 'zambia123', 'lusaka123', 'youcart123', 'zedmarket',
]);

export function passwordProblem(password: string, email: string): string | null {
  if (password.length < 8) return 'Use a password with at least 8 characters.';
  const lower = password.toLowerCase();
  if (COMMON.has(lower)) return 'That password is too easy to guess. Choose something less common.';
  if (/^(.)\1+$/.test(password)) return 'A password of one repeated character is too easy to guess.';
  const local = email.trim().toLowerCase().split('@')[0] ?? '';
  if (local.length >= 4 && lower.includes(local)) return 'Your password should not contain your email name.';
  return null;
}

// After 5 wrong attempts within a minute the sign-in button waits. Returns how many seconds to wait (0 = go ahead).
export const MAX_FAILURES = 5;
export const WINDOW_MS = 60_000;

export function signInWait(failures: readonly number[], now: number = Date.now()): number {
  const recent = failures.filter((t) => now - t < WINDOW_MS).sort((a, b) => a - b);
  if (recent.length < MAX_FAILURES) return 0;
  const oldestCounted = recent[recent.length - MAX_FAILURES]!;
  return Math.max(0, Math.ceil((oldestCounted + WINDOW_MS - now) / 1000));
}
