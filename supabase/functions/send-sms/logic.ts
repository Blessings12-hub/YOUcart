// Pure helpers for the send-sms Edge Function. No network and no Deno APIs here, so they can be unit tested.

export const SMS_TEXT = (otp: string) =>
  `Your YOUcart verification code is ${otp}. It expires in 5 minutes. Do not share this code with anyone.`;

// Supabase gives the number as digits (260977123456) or with a plus. Only Zambian mobile numbers are allowed through:
// this is also a spending control, because a text to any other country could cost more.
// Returns the number in international form with a plus, which is what BulkSMS wants.
export function smsNumber(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const digits = raw.replace(/[^\d]/g, '');
  return /^260[579]\d{8}$/.test(digits) ? `+${digits}` : null;
}

export function validOtp(raw: unknown): string | null {
  return typeof raw === 'string' && /^\d{4,10}$/.test(raw) ? raw : null;
}

// A sender name is up to 11 letters or digits (no spaces). Empty means "send without a name" and BulkSMS picks its own.
export function senderName(raw: string | undefined | null): string | null {
  const v = (raw ?? '').trim();
  return /^[A-Za-z0-9]{1,11}$/.test(v) ? v : null;
}

// BulkSMS.com REST API v1: POST https://api.bulksms.com/v1/messages with HTTP Basic login (token id : token secret).
// Body: { to, body, from? }. Written from BulkSMS's public descriptions and NOT yet proven with a real text.
export function bulksmsBody(to: string, message: string, from: string | null) {
  return from ? { to, body: message, from } : { to, body: message };
}

export function basicAuth(tokenId: string, tokenSecret: string): string {
  return `Basic ${btoa(`${tokenId}:${tokenSecret}`)}`;
}

export type SmsOutcome =
  | { ok: true }
  | { ok: false; reason: 'credit' | 'credentials' | 'busy' | 'rejected' | 'unreadable'; text: string };

const CALM = 'We cannot send text messages right now. Please try again later or use your email.';

// 201 or 200 with a list whose first item is not marked as failed counts as accepted. "Accepted" is not "delivered".
// 401/403 = bad token, 402 = out of credit (our best reading of BulkSMS), 429 = too many requests. Anything else = rejected.
export function readSmsReply(httpStatus: number, body: unknown): SmsOutcome {
  if (httpStatus === 401 || httpStatus === 403) return { ok: false, reason: 'credentials', text: CALM };
  if (httpStatus === 402) return { ok: false, reason: 'credit', text: CALM };
  if (httpStatus === 429) return { ok: false, reason: 'busy', text: 'Too many text messages were requested. Please wait a minute and try again.' };
  if (httpStatus === 200 || httpStatus === 201) {
    const first = Array.isArray(body) ? body[0] : null;
    if (!first || typeof first !== 'object') return { ok: false, reason: 'unreadable', text: 'The text message company sent an answer we could not read. Try again.' };
    const type = String((first as { status?: { type?: unknown } }).status?.type ?? '').toUpperCase();
    if (type === 'ACCEPTED' || type === 'SENT' || type === 'DELIVERED' || type === '') return { ok: true };
    if (/CREDIT/.test(type)) return { ok: false, reason: 'credit', text: CALM };
    return { ok: false, reason: 'rejected', text: 'The text message could not be sent. Check the number and try again.' };
  }
  return { ok: false, reason: 'rejected', text: 'The text message could not be sent. Check the number and try again.' };
}
