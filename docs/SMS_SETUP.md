# Text message (SMS) codes with Ontech BulkSMS

**State of the code:** written and unit tested, **never run against the real Ontech or the real Supabase hook**. Real delivery on MTN, Airtel and Zamtel still has to be proven (test list at the bottom).

## How it works (plain version)
1. A signed-in person opens **Settings, Security, Phone number**, types their number and asks for a code.
2. Supabase Auth makes the code and checks it. We never make a second code.
3. Supabase calls our **send-sms** function (the "Send SMS hook"). It checks the signature, checks the master switch, then asks Ontech to send the text.
4. The person types the code. The number is now verified and linked to **the account they are already in**. Nothing creates a second account.

Phone sign-in ("Use my phone number") only works for accounts that already have a verified number. It never creates a new account, and Supabase does not send a text to an unknown number.

## The switch (use it to test without using up credits)
**Staff, Switches, "SMS verification codes (Ontech BulkSMS)"**, off by default.
- **Off:** nothing is ever sent, even if someone calls Supabase directly (the function asks the database first). A confirmed email is enough for "contact verified". People can still save a number in their profile.
- **On:** codes are sent and each one uses paid credit. A verified phone **and** a confirmed email are required again for new verifications.
- "Sign in with phone number" is a second switch and also needs this one on.

Tip: turn it on, test one number, turn it off.

## Set-up steps (once per project: test first, live later)
1. **Ontech:** create the business account, claim the 20 free credits, API Keys, Generate Key (copy the **Access ID**). Ask for the sender name **YOUcart** to be approved (11 characters at most).
2. **IP whitelist, the big risk:** Ontech says each key works only from IP addresses you whitelist. Supabase Edge Functions do **not** have a fixed outgoing IP, so Ontech may refuse every request. Ask Ontech whether they can lift or widen the whitelist for this key. If not, we need a small relay on a server with a fixed IP (a cheap VPS) that the function calls. I could not confirm which of these Ontech will accept. Do not go live before this is settled.
3. **Deploy the function:** GitHub, Actions, **Deploy the SMS sender**, Run workflow, pick **test**.
4. **Secrets:** Supabase, Edge Functions, Secrets. Add `ONTECH_API_KEY` (the Access ID) and `ONTECH_SENDER_ID`. Never put these in the app or in GitHub.
5. **Hook:** Supabase, Authentication, Hooks, **Send SMS**, choose HTTPS, enter the function address (`https://<project>.supabase.co/functions/v1/send-sms`), generate the secret, copy it, and add it as the secret `SEND_SMS_HOOK_SECRET`.
6. **Phone sign-in provider:** Authentication, Sign In / Providers, Phone: enable it. Keep "Confirm phone" on.
7. **Limits in Supabase (not only in the app):** Authentication, Rate Limits: keep SMS sends low (for example 5 per hour per number is the plan), OTP length 6, expiry 300 seconds, and **CAPTCHA on** (needs the Turnstile steps in TURNSTILE_SETUP.md).
8. Staff, Switches: turn on **SMS verification codes** for the test only.

## What the code deliberately does
- Sends only to Zambian mobile numbers (+260 5, 7 or 9). Anything else is refused before it can cost money.
- Logs only the last 4 digits and the kind of failure. Never the code or the key.
- Out of credit or a bad key shows the person a calm message, with no details.
- One text style for all uses: "Your YOUcart verification code is 123456. It expires in 5 minutes. Do not share this code with anyone." (The hook does not clearly say whether it is a sign-up, sign-in or change, so there is one wording.)
- Delivery reports (Ontech's status endpoint) are **not recorded yet**. Ontech's reply says accepted, not delivered. This is a later step.

## Not yet proven (do before switching on for the public)
Real text on MTN, Airtel and Zamtel; wrong and expired code; resend countdown; rate limit; CAPTCHA; out of credit; Ontech down; a number already linked to another account; email sign-in and password reset still work.
