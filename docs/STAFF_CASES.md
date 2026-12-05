# Conversations with users, help chat and support numbers

## What exists
- **Users get help in a chat.** Help page → "Chat with our helper" (AI) or "Message our team". Everything ends in a chat thread. The Messages tab has a pinned "YOUcart Support" row.
- **Staff start a conversation only about something specific**: a listing, seller, business, order or report. Fixed message types (question, need information, concern, warning, decision, notice) with templates; some need a note (minimum length shown in the screen).
- **Users see "YOUcart team"**, never a staff name. Staff see names.
- **Complaints** come from a user about a specific listing, seller, business or order (button on those pages). The other side is only contacted by a separate staff conversation, and staff are told never to reveal who complained.
- **Deadlines**: reply-by date (setting `cases.reply_days`, default 7); unanswered cases auto-close in the daily retention job with code `no_reply`; late ones show in the "Late" view.
- **Audit**: every staff action on a case is written to the audit log.
- **Who can do what**: moderators – listing, seller, business, report cases. Support and Tech admin – all. Messages cannot be edited or deleted by users.
- **Guard**: staff messages asking for passwords, codes or card details are refused by the database (a guard rail only).

## Support numbers and AI switch
Staff tools → People and support → "Support numbers and AI helper". Support or Tech admin add numbers (max 8); they show at the end of the AI chat and on the help page. Only a Tech admin switches the AI helper off or on (needs a reason, audited).

## Setting up the AI helper (one time, per Supabase project)
1. Run migrations 0065 and 0066 on that project.
2. Deploy the function: `supabase functions deploy support-assistant`.
3. In the Supabase dashboard → Edge Functions → Secrets, add `GEMINI_API_KEY` (a Google AI Studio key; never paste it in chat). Optional `ASSISTANT_MODEL` – the default name in the code (`gemini-3.8-flash`) came from Google's docs page and may change, so check it against Google's current model list.
Until the key is added the helper shows fixed text plus the support numbers.
The AI can be wrong and cannot see anyone's account. It is limited to 40 messages an hour per person.

## Open items
Retention of case messages and the AI data flow: see docs/LEGAL_DATA_MAPPING.md.
