// The YOUcart Assistant: a small AI helper in the support chat.
//
// What it is: it answers general "how do I..." questions in plain English and, when it is finished or cannot help,
// the app shows the support phone numbers and a button to message the team. It is stateless: nothing is saved by this
// function. The app sends the last few messages each time.
//
// What it is NOT: it cannot see any account, order, payment or listing, and it cannot do anything (no refunds, no bans).
//
// Safety:
//   * The caller's own JWT is used, so the database knows who is asking and applies the on/off switch and the hourly
//     limit (public.assistant_check). Signed-out callers are refused.
//   * Messages are limited in number and length. Replies are limited in length.
//   * Phone numbers are never taken from the model: any long digit string in a reply is removed. The app adds the real
//     numbers from the support_contacts table.
//   * If the GEMINI_API_KEY secret is missing, or the AI service fails, the function returns fixed help text and
//     finished = true so the app shows the numbers. The chat never dead-ends.
//
// Deploy:  supabase functions deploy support-assistant      (production AND preview/test projects)
// Secrets: GEMINI_API_KEY (you add it in the Supabase dashboard, never in code or chat).
//          ASSISTANT_MODEL (optional). Default "gemini-3.8-flash". Check the name is current before relying on it.
//          SUPABASE_URL and SUPABASE_ANON_KEY are provided by Supabase.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

import { corsHeaders } from './cors.ts';

const makeJson = (cors: Record<string, string>) => (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });

const MAX_TURNS = 12;
const MAX_CHARS = 600;
const END = '[[END]]';

// Shown whenever the AI cannot answer: key missing, free allowance used up (HTTP 429), service down, or timeout.
const FALLBACK = 'Sorry, the AI helper is unavailable right now. Please call one of the support numbers below, or message our team and a person will reply.';

const SYSTEM = `You are the YOUcart Assistant, an AI helper inside YOUcart, a marketplace app in Zambia where people buy and sell.
Style: warm, short (under 110 words), plain English, short sentences. If asked, say you are an AI.
You cannot see anyone's account, orders, payments or listings, and you cannot take actions (no refunds, bans, approvals or changes). Say so if asked to.
Never ask for, or accept, passwords, PINs, one-time codes, card numbers or mobile money details. If the person starts to share them, tell them to stop and not to share them with anyone.
Never invent policies, fees, prices, delivery times, dates or phone numbers. If you are not sure, say so and suggest messaging the team.
What you can say about the app (only this):
- Listings can be checked by a moderator before they appear. A listing that needs changes shows what to fix under Account > My products.
- To report a listing or a person, use the Report button on the listing or the seller page. Reports, disputes and appeals are listed under Account > Disputes, appeals and reports.
- Orders are in the Orders tab. If something is wrong with an order, open the order and start a dispute, or message our team.
- Messages from our team appear in the Messages tab under "YOUcart Support" (the first row).
- To sell, a person becomes a verified seller from the Account tab ("Become an individual seller" or "Register a business").
Safety: if someone describes a scam, threats or danger, tell them to stop talking to that person, not to pay or share codes, to use Report, and to message the team.
When your answer is complete, or you cannot help, end your last message with the exact marker ${END}. After that the app shows the support phone numbers and a button to message the team. Do not write phone numbers yourself.`;

type Turn = { role: 'user' | 'assistant'; content: string };

function clean(turns: unknown): Turn[] | null {
  if (!Array.isArray(turns) || turns.length === 0 || turns.length > MAX_TURNS) return null;
  const out: Turn[] = [];
  for (const t of turns) {
    if (!t || (t.role !== 'user' && t.role !== 'assistant') || typeof t.content !== 'string') return null;
    const content = t.content.replace(/\s+/g, ' ').trim().slice(0, MAX_CHARS);
    if (!content) return null;
    out.push({ role: t.role, content });
  }
  if (out[0].role !== 'user' || out[out.length - 1].role !== 'user') return null;
  for (let i = 1; i < out.length; i++) if (out[i].role === out[i - 1].role) return null;
  return out;
}

// Long digit strings are removed so the model can never hand out a number of its own.
function stripNumbers(text: string): string {
  return text.replace(/\+?\d[\d\s().-]{6,}\d/g, '[number removed]');
}

Deno.serve(async (req) => {
  // Worked out per request, so two callers at the same time can never share headers.
  const cors = corsHeaders(req.headers.get('Origin'), Deno.env.get('ALLOWED_ORIGINS'));
  const json = makeJson(cors);
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);

  const auth = req.headers.get('Authorization') ?? '';
  const url = Deno.env.get('SUPABASE_URL');
  const anon = Deno.env.get('SUPABASE_ANON_KEY');
  if (!auth || !url || !anon) return json({ error: 'Sign in first.' }, 401);

  const caller = createClient(url, anon, { global: { headers: { Authorization: auth } }, auth: { persistSession: false } });
  const check = await caller.rpc('assistant_check');
  if (check.error) {
    const m = check.error.message || 'The helper is not available right now.';
    return json({ error: m }, /limit|too many|slow down/i.test(m) ? 429 : 403);
  }

  let body: { messages?: unknown };
  try { body = await req.json(); } catch { return json({ error: 'Bad request.' }, 400); }
  const turns = clean(body.messages);
  if (!turns) return json({ error: 'Send between 1 and 12 short messages, starting and ending with the person.' }, 400);
  const userTurns = turns.filter((t) => t.role === 'user').length;

  const key = Deno.env.get('GEMINI_API_KEY');
  if (!key) return json({ reply: FALLBACK, finished: true, ai: false });

  try {
    const ctl = new AbortController();
    const timer = setTimeout(() => ctl.abort(), 20000);
    const model = Deno.env.get('ASSISTANT_MODEL') || 'gemini-3.8-flash';
    const res = await fetch(`https://generativelanguage.googleapis.com/v1beta/models/${encodeURIComponent(model)}:generateContent`, {
      method: 'POST',
      signal: ctl.signal,
      headers: { 'x-goog-api-key': key, 'content-type': 'application/json' },
      body: JSON.stringify({
        system_instruction: { parts: [{ text: SYSTEM }] },
        contents: turns.map((t) => ({ role: t.role === 'assistant' ? 'model' : 'user', parts: [{ text: t.content }] })),
        generationConfig: { maxOutputTokens: 350 },
      }),
    });
    clearTimeout(timer);
    if (!res.ok) {
      console.error('assistant: AI service returned', res.status);
      return json({ reply: FALLBACK, finished: true, ai: false });
    }
    const data = await res.json();
    let text = String(
      (data?.candidates?.[0]?.content?.parts ?? []).map((p: { text?: string }) => p?.text ?? '').join(''),
    ).trim();
    if (!text) return json({ reply: FALLBACK, finished: true, ai: false });
    const marked = text.includes(END);
    text = stripNumbers(text.split(END).join('')).trim().slice(0, 900);
    // After 6 questions the chat wraps up and shows the numbers, so it cannot go on for ever.
    return json({ reply: text, finished: marked || userTurns >= 6, ai: true });
  } catch (e) {
    console.error('assistant: call failed', e instanceof Error ? e.message : 'unknown');
    return json({ reply: FALLBACK, finished: true, ai: false });
  }
});
