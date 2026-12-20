# If personal data is lost, stolen or seen by the wrong person

Plain steps for the owner. Draft: a Zambian lawyer must check it. As I understand the Data Protection Act No. 3 of 2021 (section number from a summary, please verify), the Data Protection Commissioner must be told within 24 hours of a breach being noticed, and the people affected must be told when the breach is likely to harm them.

## First hour
1. Write down the time you found out and who found it. Keep this note.
2. Stop the leak. Examples: sign out all users (Supabase Auth), rotate the key that leaked (Supabase → Project settings → API), remove a staff member (YOUcart → Staff), make a storage bucket private.
3. Do not delete logs or records. Evidence is needed.

## Within 24 hours
4. Tell the Data Protection Commissioner (ask your lawyer for the current form and address).
5. Write down: what data (names, phone numbers, ID documents, messages), how many people, how it happened, what you did.

## Then
6. Tell affected people in plain words: what happened, what data, what to do (change password, watch for scam calls), who to contact.
7. Fix the cause and add a test. Record it in `docs/SECURITY_REGISTER.md`.

## Where to look in the system
- Supabase → Logs (Auth, API, Postgres) for who did what and when.
- The staff audit trail inside the YOUcart staff area.
- Vercel → Logs for the website.

## Gaps (not yet built)
- No breach register table or countdown timer in the app. Offered, needs your go-ahead.
- Contact details of the Commissioner and a named person in charge (DPO) are for you and your lawyer to fill in.
