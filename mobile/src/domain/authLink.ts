// What an email link from Supabase carries when it opens the app: a password reset, a confirmed sign-up, a changed email.
// Pure text handling, no network, so it can be tested.

export type AuthLinkKind = 'recovery' | 'signup' | 'invite' | 'magiclink' | 'email_change' | 'other';

export type AuthLink =
  | { status: 'none' }
  | { status: 'session'; kind: AuthLinkKind; accessToken: string; refreshToken: string }
  | { status: 'error'; code: string; message: string };

function params(url: string): URLSearchParams {
  const hashAt = url.indexOf('#');
  const hash = hashAt >= 0 ? url.slice(hashAt + 1) : '';
  const beforeHash = hashAt >= 0 ? url.slice(0, hashAt) : url;
  const queryAt = beforeHash.indexOf('?');
  const merged = new URLSearchParams(queryAt >= 0 ? beforeHash.slice(queryAt + 1) : '');
  // Supabase puts its answer after the # sign, so that part wins.
  new URLSearchParams(hash).forEach((value, key) => merged.set(key, value));
  return merged;
}

const KINDS: Record<string, AuthLinkKind> = {
  recovery: 'recovery',
  signup: 'signup',
  invite: 'invite',
  magiclink: 'magiclink',
  email_change: 'email_change',
};

export function parseAuthLink(url: string | null | undefined): AuthLink {
  if (!url) return { status: 'none' };
  const p = params(url);
  const failure = p.get('error_code') ?? p.get('error');
  if (failure) return { status: 'error', code: failure, message: p.get('error_description') ?? '' };
  const accessToken = p.get('access_token');
  const refreshToken = p.get('refresh_token');
  if (accessToken && refreshToken) {
    return { status: 'session', kind: KINDS[p.get('type') ?? ''] ?? 'other', accessToken, refreshToken };
  }
  return { status: 'none' };
}

// Plain words for a link that did not work.
export function authLinkProblemText(code: string): string {
  if (/otp_expired|expired/i.test(code)) return 'This link has expired or was already used. Ask for a new one.';
  if (/access_denied/i.test(code)) return 'This link did not work. It may have expired or been opened already. Ask for a new one.';
  return 'This link did not work. Ask for a new one.';
}
