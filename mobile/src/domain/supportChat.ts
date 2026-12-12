// Pure helpers for the support chat and the staff case screens.

export type ChatTurn = { role: 'user' | 'assistant'; content: string };

export const ASSISTANT_MAX_TURNS = 12;
export const ASSISTANT_MAX_CHARS = 600;

// What is sent to the AI helper: the most recent messages, trimmed, starting and ending with the person.
export function assistantPayload(turns: ChatTurn[]): ChatTurn[] {
  let recent = turns.slice(-ASSISTANT_MAX_TURNS).map((t) => ({ role: t.role, content: t.content.replace(/\s+/g, ' ').trim().slice(0, ASSISTANT_MAX_CHARS) }));
  while (recent.length > 0 && recent[0]?.role !== 'user') recent = recent.slice(1);
  return recent;
}

export function assistantProblem(text: string): string | null {
  const t = text.trim();
  if (t.length < 2) return 'Write your question first.';
  if (t.length > ASSISTANT_MAX_CHARS) return `Please keep it under ${ASSISTANT_MAX_CHARS} characters.`;
  return null;
}

// A tap-to-call link. Only digits and a leading plus are kept.
export function telHref(phone: string): string {
  const digits = phone.replace(/[^\d+]/g, '');
  return `tel:${digits}`;
}

// Phone numbers staff type in: digits, spaces and an optional leading plus, 7 to 20 characters. The database checks the same.
export function phoneProblem(phone: string): string | null {
  return /^\+?[0-9][0-9 ]{5,18}[0-9]$/.test(phone.trim()) ? null : 'Enter a phone number with digits only, for example +260 97 1234567.';
}

export const CASE_KINDS: { key: string; label: string; help: string }[] = [
  { key: 'question', label: 'Question', help: 'Ask the person something about this.' },
  { key: 'need_info', label: 'We need more information', help: 'Ask for details or proof. A note is needed.' },
  { key: 'concern', label: 'A concern was raised', help: 'Tell them something was reported and ask for their side. Never say who reported it.' },
  { key: 'warning', label: 'Warning', help: 'A formal warning. A clear reason of at least 20 characters is needed.' },
  { key: 'decision', label: 'Decision', help: 'Tell them what was decided and why. A reason of at least 20 characters is needed.' },
  { key: 'notice', label: 'Notice', help: 'A general message about this.' },
];

export const CASE_MIN_NOTE: Record<string, number> = { question: 0, need_info: 10, concern: 0, warning: 20, decision: 20, notice: 10 };

export function caseKindLabel(kind: string | null | undefined): string {
  return CASE_KINDS.find((k) => k.key === kind)?.label ?? 'Message';
}

export type CaseSubject = 'listing' | 'seller' | 'business' | 'order' | 'report';

export function caseNoteProblem(kind: string, note: string): string | null {
  const need = CASE_MIN_NOTE[kind] ?? 0;
  const len = note.trim().length;
  if (len < need) return `Write a note of at least ${need} characters for this kind of message.`;
  if (len > 1000) return 'Keep the note under 1000 characters.';
  return null;
}

// Staff must not ask for secrets. The database refuses the obvious wording; this warns before sending.
export function secretRequestWarning(text: string): string | null {
  const cleaned = text.replace(/(never|do not|don't|dont|must not|should not|not to)\s+(send|give|share|tell|provide|type|enter|read( out)?|reply with|confirm|text|whatsapp)/gi, '');
  return /(send|give|share|tell|provide|type|enter|read( out)?|reply with|confirm|text|whatsapp)\s+(me|us|them)?\s*(with|the|your|ur)?\s*(account\s+)?(password|passcode|pass code|pin|otp|one[- ]?time\s+(code|password|pin)|verification\s+code|security\s+code|cvv|cvc|card\s+number|secret\s+code|2fa\s+code)/i.test(cleaned)
    ? 'Never ask anyone for a password, PIN, code or card details.'
    : null;
}

// How a case reads to the person: it came from the team, not from a named person.
export function senderLabel(role: 'customer' | 'staff', mine: boolean): string {
  if (role === 'staff') return 'YOUcart team';
  return mine ? 'You' : 'Customer';
}

export function replyByLabel(replyBy: string | null | undefined, now: Date = new Date()): string | null {
  if (!replyBy) return null;
  const t = new Date(replyBy).getTime();
  if (Number.isNaN(t)) return null;
  const days = Math.ceil((t - now.getTime()) / 86400000);
  if (days <= 0) return 'Please reply today';
  if (days === 1) return 'Please reply within 1 day';
  return `Please reply within ${days} days`;
}

// Staff can send one of the support numbers into a chat. The words around the number are plain text.
export function supportNumberMessage(label: string, phone: string, hours?: string | null): string {
  const when = hours && hours.trim() ? ` (${hours.trim()})` : '';
  return `You can call ${label.trim()} on ${phone.trim()}${when}. Tap the number to call.`;
}

// Splits a message into plain text and phone numbers, so the app can make the numbers tappable.
// Only numbers that look like phone numbers (7 to 15 digits, optional plus and spaces) are picked out.
export type TextPart = { text: string; phone: string | null };
export function splitPhoneNumbers(text: string): TextPart[] {
  const parts: TextPart[] = [];
  const re = /\+?\d[\d ]{5,16}\d/g;
  let last = 0;
  for (const m of text.matchAll(re)) {
    const raw = m[0];
    const digits = raw.replace(/\D/g, '');
    const start = m.index ?? 0;
    if (digits.length < 7 || digits.length > 15) continue;
    if (start > last) parts.push({ text: text.slice(last, start), phone: null });
    parts.push({ text: raw, phone: raw });
    last = start + raw.length;
  }
  if (last < text.length) parts.push({ text: text.slice(last), phone: null });
  return parts.length ? parts : [{ text, phone: null }];
}
