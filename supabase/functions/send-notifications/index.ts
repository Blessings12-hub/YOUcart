// Sends queued push notifications. UNTESTED against the real Expo service:
// the database side is tested, this file has only been written, never run.
// Check the request and response shapes against Expo's push documentation before relying on it.
//
// Set these secrets on the Supabase project (never put them in the app):
//   SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY (provided by Supabase to Edge Functions), WORKER_SECRET
// Call it on a schedule with the header  x-worker-secret: <WORKER_SECRET>
// Deploy it with JWT checking OFF (--no-verify-jwt): the secret is its lock, and a scheduler has no user login to send.
//
// Email goes out through Gmail when GMAIL_USER and GMAIL_APP_PASSWORD are set (and APP_URL for the links).
// It stays off until the platform setting notifications.email_enabled is 1. SMS is not sent here.
// UNTESTED against real Gmail: check docs/EMAIL_SETUP.md before switching it on.
import { createClient } from 'npm:@supabase/supabase-js@2';
import nodemailer from 'npm:nodemailer@6.9.16';
import webpush from 'npm:web-push@3.6.7';
import { secretMatches } from './secret.ts';
import { buildEmail, gmailSettings, smtpErrorIsFinal, isWebPushToken, webPushStatusIsGone } from './logic.ts';

const EXPO_URL = 'https://exp.host/--/api/v2/push/send';
const BATCH = 100;

type Job = { delivery_id: number; channel: string; user_id: string; token: string | null; title: string; body: string | null; link: string | null };
type Ticket = { status: 'ok' | 'error'; id?: string; message?: string; details?: { error?: string } };

Deno.serve(async (req) => {
  // Two locks are accepted: WORKER_SECRET (any outside scheduler) and NOTIFY_SECRET (the database's own once-a-minute timer).
  const given = req.headers.get('x-worker-secret');
  const allowed = [Deno.env.get('WORKER_SECRET'), Deno.env.get('NOTIFY_SECRET')].filter((s): s is string => !!s);
  if (!secretMatches(given, allowed)) {
    return new Response('Not allowed', { status: 401 });
  }
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });

  const { data, error } = await db.rpc('claim_notification_deliveries', { p_limit: BATCH });
  if (error) return new Response(error.message, { status: 500 });
  const jobs = ((data ?? []) as Job[]);

  let sent = 0;
  let failed = 0;
  const allPush = jobs.filter((j) => j.channel === 'push' && j.token);
  const webJobs = allPush.filter((j) => isWebPushToken(j.token!));
  const push = allPush.filter((j) => !isWebPushToken(j.token!));

  // Email: needs the Gmail secrets. Without them the job is reported as failed, never lost.
  const mail = gmailSettings(Deno.env.get('GMAIL_USER'), Deno.env.get('GMAIL_APP_PASSWORD'));
  const appUrl = Deno.env.get('APP_URL') ?? 'https://youcart-mobile.vercel.app';
  // Port 465 on purpose: Supabase Edge Functions are said to block ports 25 and 587.
  const transport = mail
    ? nodemailer.createTransport({ host: 'smtp.gmail.com', port: 465, secure: true, connectionTimeout: 10_000, socketTimeout: 20_000, auth: { user: mail.user, pass: mail.pass } })
    : null;
  for (const j of jobs.filter((j) => j.channel === 'email')) {
    if (!transport || !mail) {
      await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: false, p_error: 'Email sender is not set up.', p_retry: false, p_disable_token: false });
      failed++;
      continue;
    }
    const { data: who } = await db.auth.admin.getUserById(j.user_id);
    const to = who?.user?.email;
    if (!to || !who?.user?.email_confirmed_at) {
      await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: false, p_error: 'No confirmed email address.', p_retry: false, p_disable_token: false });
      failed++;
      continue;
    }
    try {
      const m = buildEmail(j, appUrl);
      const info = await transport.sendMail({ from: `YOUcart <${mail.user}>`, to, subject: m.subject, text: m.text, html: m.html });
      await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: true, p_provider_ref: String(info.messageId ?? '').slice(0, 120) || null });
      sent++;
    } catch (e) {
      const msg = e instanceof Error ? e.message : 'Could not send.';
      await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: false, p_error: msg.slice(0, 200), p_retry: !smtpErrorIsFinal(msg), p_disable_token: false });
      failed++;
    }
  }

  // Web push (iPhone Home Screen app and browsers). Needs VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY and VAPID_SUBJECT (a mailto: address).
  if (webJobs.length > 0) {
    const pub = Deno.env.get('VAPID_PUBLIC_KEY');
    const priv = Deno.env.get('VAPID_PRIVATE_KEY');
    const subject = Deno.env.get('VAPID_SUBJECT') ?? 'mailto:support@youcart.app';
    let ready = false;
    if (pub && priv) {
      try {
        webpush.setVapidDetails(subject, pub, priv);
        ready = true;
      } catch {
        ready = false;
      }
    }
    for (const j of webJobs) {
      if (!ready) {
        await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: false, p_error: 'Web push is not set up.', p_retry: false, p_disable_token: false });
        failed++;
        continue;
      }
      try {
        await webpush.sendNotification(JSON.parse(j.token!), JSON.stringify({ title: j.title, body: j.body ?? '', link: j.link }), { TTL: 86_400, timeout: 15_000 });
        await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: true, p_provider_ref: null });
        sent++;
      } catch (e) {
        const status = (e as { statusCode?: number }).statusCode;
        const gone = webPushStatusIsGone(status);
        const msg = e instanceof Error ? e.message : 'Could not send.';
        await db.rpc('report_notification_delivery', {
          p_id: j.delivery_id, p_ok: false, p_error: msg.slice(0, 200), p_retry: !gone, p_disable_token: gone,
        });
        failed++;
      }
    }
  }

  // Anything else that is not push (sms) has no sender yet: hand it back for a later retry
  // without disabling anything, so it is visible as failed rather than silently lost.
  for (const j of jobs.filter((j) => j.channel === 'sms' || (j.channel === 'push' && !j.token))) {
    await db.rpc('report_notification_delivery', {
      p_id: j.delivery_id, p_ok: false, p_error: `No sender for ${j.channel}.`, p_retry: false, p_disable_token: false,
    });
    failed++;
  }

  if (push.length > 0) {
    let tickets: Ticket[] | null = null;
    let httpError = '';
    try {
      const res = await fetch(EXPO_URL, {
        method: 'POST',
        signal: AbortSignal.timeout(20_000),
        headers: { 'content-type': 'application/json', accept: 'application/json' },
        body: JSON.stringify(
          push.map((j) => ({ to: j.token, title: j.title, body: j.body ?? undefined, data: { link: j.link }, sound: 'default' })),
        ),
      });
      if (res.ok) tickets = ((await res.json()).data ?? []) as Ticket[];
      else httpError = `Push service answered ${res.status}.`;
    } catch (e) {
      httpError = e instanceof Error ? e.message : 'Could not reach the push service.';
    }

    for (let i = 0; i < push.length; i++) {
      const j = push[i];
      const t = tickets?.[i];
      if (!t) {
        await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: false, p_error: httpError || 'No answer for this message.', p_retry: true });
        failed++;
      } else if (t.status === 'ok') {
        await db.rpc('report_notification_delivery', { p_id: j.delivery_id, p_ok: true, p_provider_ref: t.id ?? null });
        sent++;
      } else {
        const gone = t.details?.error === 'DeviceNotRegistered';
        await db.rpc('report_notification_delivery', {
          p_id: j.delivery_id, p_ok: false, p_error: (t.details?.error ?? t.message ?? 'Rejected').slice(0, 200),
          p_retry: !gone, p_disable_token: gone,
        });
        failed++;
      }
    }
    // Receipts (a later check that the phone company really delivered) are not read yet.
  }

  return Response.json({ claimed: jobs.length, sent, failed });
});
