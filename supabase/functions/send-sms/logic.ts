// Pure helpers for the send-sms Edge Function. No network and no Deno APIs here, so they can be unit tested.

export const SMS_TEXT = (otp: string) =>
  `Your YOUcart verification code is ${otp}. It expires in 5 minutes. Do not share this code with anyone.`;

// Supabase gives the number as digits (260977123456) or with a plus. Only Zambian mobile numbers are allowed through:
// this is also a spending control, because a text to any other country could cost more.
export function ontechNumber(raw: unknown): string | null {
  if (typeof raw !== 'string') return null;
  const digits = raw.replace(/[^\d]/g, '');
  return /^260[579]\d{8}$/.test(digits) ? digits : null;
}

// Which number the text is for. When a signed-in person ADDS or CHANGES their number (our Security screen), Supabase puts the new
// number in user.new_phone and user.phone is still empty or holds the old one. For a phone sign-up or sign-in it is user.phone.
// Reading only user.phone made every "add my number" request fail with an invalid-number 400.
export function targetPhone(user: unknown): string | null {
  if (!user || typeof user !== 'object') return null;
  const u = user as Record<string, unknown>;
  return ontechNumber(u.new_phone) ?? ontechNumber(u.phone);
}

export function validOtp(raw: unknown): string | null {
  return typeof raw === 'string' && /^\d{4,10}$/.test(raw) ? raw : null;
}

// The JSON API of Ontech BulkSMS (https://bulksms.ontech.co.zm/developers):
// POST /smsservice/jsonapi  { auth: { api_key, sender_id }, messages: [{ phone, message }] }
export function ontechBody(apiKey: string, senderId: string, phone: string, message: string) {
  return { auth: { api_key: apiKey, sender_id: senderId }, messages: [{ phone, message }] };
}

export type OntechOutcome = { ok: true } | { ok: false; reason: 'credit' | 'credentials' | 'rejected' | 'unreadable' | 'unreachable'; text: string };

// 100 means accepted. 101 is out of credit, 102 is a bad key. Anything else is treated as a failure.
export function readOntechReply(httpOk: boolean, body: unknown): OntechOutcome {
  const status = body && typeof body === 'object' ? Number((body as Record<string, unknown>).status) : NaN;
  if (Number.isNaN(status)) return { ok: false, reason: 'unreadable', text: 'The text message company sent an answer we could not read. Try again.' };
  if (httpOk && status === 100) return { ok: true };
  if (status === 101) return { ok: false, reason: 'credit', text: 'We cannot send text messages right now. Please try again later or use your email.' };
  if (status === 102) return { ok: false, reason: 'credentials', text: 'We cannot send text messages right now. Please try again later or use your email.' };
  return { ok: false, reason: 'rejected', text: 'The text message could not be sent. Check the number and try again.' };
}
