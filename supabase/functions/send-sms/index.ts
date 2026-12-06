// Supabase "Send SMS" Auth hook: Supabase Auth makes and checks the code, this function only DELIVERS it through
// BulkSMS (bulksms.com, REST API v1). It never makes a second code.
//
// NOT YET RUN AGAINST THE REAL SERVICES. The pure parts are unit tested (logic.test.ts); the request/response shapes of the
// Supabase hook and of BulkSMS are written from their documentation and must be proven with a real text (docs/SMS_SETUP.md).
//
// Secrets (set in Supabase, Edge Functions, Secrets; never in the app or in git):
//   BULKSMS_TOKEN_ID      the API token ID from your BulkSMS account (Settings, API tokens)
//   BULKSMS_TOKEN_SECRET  the matching token secret
//   BULKSMS_SENDER        optional sender name, at most 11 letters/digits (for example YOUcart). Leave it out until approved.
//   SEND_SMS_HOOK_SECRET  the secret Supabase shows when you create the hook (starts with v1,whsec_)
//   SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided to Edge Functions by Supabase itself.
//
// Deploy with --no-verify-jwt: Supabase calls hooks with a signature, not a login token. The signature is checked below.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { Webhook } from 'npm:standardwebhooks@1.0.0';

import { basicAuth, bulksmsBody, readSmsReply, senderName, SMS_TEXT, smsNumber, validOtp } from './logic.ts';

const BULKSMS_URL = 'https://api.bulksms.com/v1/messages';

// Supabase expects this shape when a hook fails; the message is shown to the person who asked for the code.
function refuse(message: string, httpCode = 400) {
  return new Response(JSON.stringify({ error: { http_code: httpCode, message } }), {
    status: httpCode,
    headers: { 'content-type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  if (req.method !== 'POST') return new Response('Not allowed', { status: 405 });

  const tokenId = Deno.env.get('BULKSMS_TOKEN_ID');
  const tokenSecret = Deno.env.get('BULKSMS_TOKEN_SECRET');
  const hookSecret = Deno.env.get('SEND_SMS_HOOK_SECRET');
  if (!tokenId || !tokenSecret || !hookSecret) {
    console.error('[send-sms] a secret is missing; nothing was sent');
    return refuse('Text messages are not set up yet.', 500);
  }

  // 1. Only Supabase Auth may call this: check its signature.
  const payload = await req.text();
  const headers = Object.fromEntries(req.headers);
  let event: { user?: { phone?: unknown }; sms?: { otp?: unknown } };
  try {
    event = new Webhook(hookSecret.replace('v1,whsec_', '')).verify(payload, headers) as typeof event;
  } catch {
    console.error('[send-sms] bad signature');
    return refuse('Not allowed.', 401);
  }

  const phone = smsNumber(event.user?.phone);
  const otp = validOtp(event.sms?.otp);
  if (!phone || !otp) return refuse('Type a Zambian mobile number, for example 0977 123 456.');
  const tail = phone.slice(-4); // the only part of the number that is ever logged

  // 2. The master switch (Staff, Switches). While it is off nothing is sent and no credit is used.
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const { data: allowed, error: switchError } = await db.rpc('sms_sending_allowed');
  if (switchError) {
    console.error('[send-sms] could not read the switch', switchError.code);
    return refuse('We cannot send text messages right now. Please try again later.', 500);
  }
  if (allowed !== true) return refuse('Text message codes are switched off for now. Please use your email.');

  // 3. Send it.
  try {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 15000);
    const res = await fetch(BULKSMS_URL, {
      method: 'POST',
      signal: ctl.signal,
      headers: { 'content-type': 'application/json', authorization: basicAuth(tokenId, tokenSecret) },
      body: JSON.stringify(bulksmsBody(phone, SMS_TEXT(otp), senderName(Deno.env.get('BULKSMS_SENDER')))),
    });
    clearTimeout(timer);
    const body = await res.json().catch(() => null);
    const outcome = readSmsReply(res.status, body);
    if (outcome.ok) {
      console.log(`[send-sms] accepted by BulkSMS for number ending ${tail}`);
      return new Response(JSON.stringify({}), { status: 200, headers: { 'content-type': 'application/json' } });
    }
    // Log what kind of failure it was, never the code or the token.
    console.error(`[send-sms] BulkSMS refused for number ending ${tail}: ${outcome.reason}, http ${res.status}`);
    return refuse(outcome.text, outcome.reason === 'rejected' ? 400 : 502);
  } catch {
    console.error(`[send-sms] could not reach BulkSMS for number ending ${tail}`);
    return refuse('We could not reach the text message company. Please try again in a minute.', 502);
  }
});
