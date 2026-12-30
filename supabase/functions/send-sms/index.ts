// Supabase "Send SMS" Auth hook: Supabase Auth makes and checks the code, this function only DELIVERS it through
// Ontech BulkSMS (https://bulksms.ontech.co.zm/developers). It never makes a second code.
//
// NOT YET RUN AGAINST THE REAL SERVICES. The pure parts are unit tested (logic.test.ts); the request/response shapes of the
// Supabase hook and of Ontech are written from their documentation and must be proven with a real text (docs/SMS_SETUP.md).
//
// Secrets (set in Supabase, Edge Functions, Secrets; never in the app or in git):
//   ONTECH_API_KEY      the Access ID from Ontech, API Keys
//   ONTECH_SENDER_ID    the approved sender name, at most 11 characters (for example YOUcart)
//   SEND_SMS_HOOK_SECRET  the secret Supabase shows when you create the hook (starts with v1,whsec_)
//   SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided to Edge Functions by Supabase itself.
//
// Deploy with --no-verify-jwt: Supabase calls hooks with a signature, not a login token. The signature is checked below.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { Webhook } from 'npm:standardwebhooks@1.0.0';

import { ontechBody, readOntechReply, SMS_TEXT, targetPhone, validOtp } from './logic.ts';

const ONTECH_URL = 'https://bulksms.ontech.co.zm/smsservice/jsonapi';

// Supabase expects this shape when a hook fails; the message is shown to the person who asked for the code.
function refuse(message: string, httpCode = 400) {
  return new Response(JSON.stringify({ error: { http_code: httpCode, message } }), {
    status: httpCode,
    headers: { 'content-type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Not allowed', { status: 405 });

  const apiKey = Deno.env.get('ONTECH_API_KEY');
  const senderId = Deno.env.get('ONTECH_SENDER_ID');
  const hookSecret = Deno.env.get('SEND_SMS_HOOK_SECRET');
  if (!apiKey || !senderId || !hookSecret) {
    console.error('[send-sms] a secret is missing; nothing was sent');
    return refuse('Text messages are not set up yet.', 500);
  }

  // 1. Only Supabase Auth may call this: check its signature.
  const payload = await req.text();
  const headers = Object.fromEntries(req.headers);
  let event: { user?: { phone?: unknown; new_phone?: unknown }; sms?: { otp?: unknown } };
  try {
    event = new Webhook(hookSecret.replace('v1,whsec_', '')).verify(payload, headers) as typeof event;
  } catch {
    console.error('[send-sms] bad signature');
    return refuse('Not allowed.', 401);
  }

  const phone = targetPhone(event.user);
  const otp = validOtp(event.sms?.otp);
  if (!phone || !otp) {
    // Say which part was missing, never the values, so the next failure can be diagnosed from the function logs.
    console.error(`[send-sms] refused: number ${phone ? 'ok' : 'missing or not Zambian'}, code ${otp ? 'ok' : 'missing'}, user.phone ${event.user?.phone ? 'set' : 'empty'}, user.new_phone ${event.user?.new_phone ? 'set' : 'empty'}`);
    return refuse('Type a Zambian mobile number, for example 0977 123 456.');
  }
  const tail = phone.slice(-4); // the only part of the number that is ever logged

  // 2. The master switch (Staff, Switches). While it is off nothing is sent and no credit is used.
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const { data: allowed, error: switchError } = await db.rpc('sms_sending_allowed');
  if (switchError) {
    console.error('[send-sms] could not read the switch', switchError.code);
    return refuse('We cannot send text messages right now. Please try again later.', 500);
  }
  if (allowed !== true) return refuse('Text message codes are switched off for now. Please use your email.');

  // 2b. Spending guard: a cap per number per hour and per day, so nobody can run up the SMS bill.
  const { data: verdict, error: guardError } = await db.rpc('sms_hook_allow', { p_phone: phone });
  if (guardError) {
    console.error('[send-sms] could not check the spending guard', guardError.code);
    return refuse('We cannot send text messages right now. Please try again later.', 500);
  }
  if (verdict === 'phone_limit') {
    console.error(`[send-sms] too many codes for number ending ${tail}`);
    return refuse('Too many codes were sent to this number. Please wait an hour, or use your email.', 429);
  }
  if (verdict === 'day_limit') {
    console.error('[send-sms] the daily cap is reached');
    return refuse('Text message codes are paused for now. Please try again later or use your email.', 429);
  }

  // 3. Send it. Ontech accepts the message only when it answers status 100.
  try {
    const res = await fetch(ONTECH_URL, {
      method: 'POST',
      signal: AbortSignal.timeout(4_000),
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify(ontechBody(apiKey, senderId, phone, SMS_TEXT(otp))),
    });
    const body = await res.json().catch(() => null);
    const outcome = readOntechReply(res.ok, body);
    // Keep Ontech's own answer in the logs (with the code and full number blanked) so a missing text can be traced to it.
    const reply = JSON.stringify(body ?? null).split(otp).join('******').split(phone).join(`***${tail}`).slice(0, 400);
    console.log(`[send-sms] Ontech answered http ${res.status}: ${reply}`);
    if (outcome.ok) {
      console.log(`[send-sms] accepted by Ontech for number ending ${tail}`);
      return new Response(JSON.stringify({}), { status: 200, headers: { 'content-type': 'application/json' } });
    }
    // Log what kind of failure it was, never the code or the key.
    console.error(`[send-sms] Ontech refused for number ending ${tail}: ${outcome.reason}, http ${res.status}`);
    return refuse(outcome.text, outcome.reason === 'rejected' ? 400 : 502);
  } catch {
    console.error(`[send-sms] could not reach Ontech for number ending ${tail}`);
    return refuse('We could not reach the text message company. Please try again in a minute.', 502);
  }
});
