// Pure helpers for sending notification emails. No network and no Deno APIs here, so they can be unit tested.

const escapeHtml = (s: string) =>
  s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');

// Only links that start with a single slash are app pages. Anything else (another site, a script) is dropped.
export function appLink(base: string, link: string | null | undefined): string | null {
  if (!link || !link.startsWith('/') || link.startsWith('//')) return null;
  return base.replace(/\/+$/, '') + link;
}

export type EmailJob = { title: string; body: string | null; link: string | null };

export function buildEmail(job: EmailJob, base: string): { subject: string; text: string; html: string } {
  const subject = job.title.replace(/[\r\n]+/g, ' ').trim().slice(0, 150) || 'YOUcart';
  const url = appLink(base, job.link);
  const body = (job.body ?? '').trim();
  const text = [body, url ? `Open it here: ${url}` : '', 'You are getting this because of your YOUcart notification settings.']
    .filter(Boolean)
    .join('\n\n');
  const html =
    `<div style="font-family:Arial,sans-serif;max-width:480px;margin:auto;padding:16px">` +
    `<h2 style="margin:0 0 12px">${escapeHtml(subject)}</h2>` +
    (body ? `<p style="margin:0 0 16px;line-height:1.5">${escapeHtml(body)}</p>` : '') +
    (url ? `<p><a href="${escapeHtml(url)}" style="background:#0a7;color:#fff;padding:10px 16px;border-radius:6px;text-decoration:none">Open YOUcart</a></p>` : '') +
    `<p style="color:#666;font-size:12px">You are getting this because of your YOUcart notification settings.</p></div>`;
  return { subject, text, html };
}

// Gmail needs a full address and a 16-letter app password (shown with spaces, used without).
export function gmailSettings(user: string | undefined, pass: string | undefined) {
  const u = (user ?? '').trim();
  const p = (pass ?? '').replace(/\s+/g, '');
  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(u) || p.length < 8) return null;
  return { user: u, pass: p };
}

// A wrong password will never fix itself by retrying; a busy server or a full daily quota will.
export function smtpErrorIsFinal(message: string): boolean {
  if (/quota|limit exceeded|too many|rate/i.test(message)) return false;
  return /\b(535|550|553|554)\b|invalid (login|recipient)|mailbox (unavailable|not found)/i.test(message);
}

// Browser (web push) subscriptions are stored as text that starts with "{"; phone tokens are not.
export function isWebPushToken(token: string): boolean {
  if (!token.startsWith('{')) return false;
  try {
    const s = JSON.parse(token);
    return typeof s?.endpoint === 'string' && s.endpoint.startsWith('https://') && typeof s?.keys?.p256dh === 'string' && typeof s?.keys?.auth === 'string';
  } catch {
    return false;
  }
}

// The browser's push service says 404 or 410 when a person has removed the app or turned notifications off.
export function webPushStatusIsGone(status: number | undefined): boolean {
  return status === 404 || status === 410;
}
