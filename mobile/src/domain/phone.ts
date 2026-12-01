// Phone sign-in helpers for Zambian numbers. Nothing here sends anything: it only cleans up what the person typed.

// Accepts 0977123456, 977123456, 260977123456, +260 977 123 456, 097-712-3456. Returns +260977123456.
// A Zambian mobile number has 9 digits after the country code 260, starting with 5, 7 or 9. 07 and 09 numbers are MTN, Airtel and Zamtel; 05 numbers (+2605…) are accepted too.
export function normalizeZambianNumber(input: string): { phone: string } | { error: string } {
  let digits = input.replace(/[^\d+]/g, '');
  if (digits.startsWith('+')) digits = digits.slice(1);
  else if (digits.startsWith('00')) digits = digits.slice(2);
  if (digits.startsWith('260')) digits = digits.slice(3);
  else if (digits.startsWith('0')) digits = digits.slice(1);
  if (!/^\d+$/.test(digits)) return { error: 'Type your phone number using digits only.' };
  if (digits.length !== 9) return { error: 'A Zambian mobile number has 9 digits after the 0, for example 0977 123 456.' };
  if (!/^[579]/.test(digits)) return { error: 'Mobile numbers start with 05, 07 or 09, for example 0977 123 456.' };
  return { phone: `+260${digits}` };
}

// +260977123456 -> 0977 123 456, the way people write it. Anything that is not a Zambian number is returned as it is.
export function formatLocalNumber(phone: string): string {
  const m = /^\+260([579]\d{2})(\d{3})(\d{3})$/.exec(phone);
  return m ? `0${m[1]} ${m[2]} ${m[3]}` : phone;
}

// What the profile screen does with the phone box: empty means "remove it", otherwise clean it up or explain the problem.
export function phoneForSave(input: string): { phone: string | null } | { error: string } {
  if (input.trim() === '') return { phone: null };
  const r = normalizeZambianNumber(input);
  return 'error' in r ? r : { phone: r.phone };
}

export function maskPhone(phone: string): string {
  return phone.length < 8 ? phone : `${phone.slice(0, 6)}***${phone.slice(-3)}`;
}

// The code is digits only. Supabase sends 6 digits by default; accept 6 to 8 in case that setting changes.
export function parseOtp(input: string): { code: string } | { error: string } {
  const code = input.replace(/\s/g, '');
  if (!/^\d{6,8}$/.test(code)) return { error: 'Type the code from the text message (6 digits).' };
  return { code };
}

export const OTP_RESEND_SECONDS = 60;

export function resendWait(sentAt: number, now: number = Date.now()): number {
  return Math.max(0, OTP_RESEND_SECONDS - Math.floor((now - sentAt) / 1000));
}
