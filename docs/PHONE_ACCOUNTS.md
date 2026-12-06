# Phone number accounts (no text messages yet)

People can create an account and sign in with a **Zambian phone number and a password**. No text message is sent, so no SMS cost.

## Turn it on
1. Supabase (each project): Authentication, Sign In / Providers, **Phone**: enable it and turn **"Enable phone confirmations" OFF**. (If it stays on, Supabase tries to text a code and sign-up fails.)
2. Staff, Switches: turn on **"Create an account and sign in with a phone number"** (`auth.phone.enabled`).
3. Keep CAPTCHA on (see TURNSTILE_SETUP.md): without confirmation, it is the main guard against bots.

## What to know (honest limits)
- The number is **not proven** to belong to the person. Someone could register another person's number. For now that only blocks the real owner from using that number; it does not give access to anyone's account.
- With confirmations off, Supabase may mark the number as confirmed by itself. The app therefore **ignores** that and shows "not verified" until the switch below is on.
- Phone-only people cannot apply to sell until they add and confirm an **email** (the application screen offers this).
- **Before turning on SMS confirmation later:** numbers saved while it was off were never checked. Clear the confirmed mark on them first, so they are asked to verify. This is a one-line database job; ask for it when the SMS company is chosen.
- Forgot password for a phone account: no reset by text yet. Use the email once added, or support.

## Later: confirming numbers by text (set-up guide: docs/SMS_SETUP.md)
The switch **"Confirm phone numbers by text message"** (`sms.verification.enabled`) stays OFF. When a text message company is chosen, a sender is connected to Supabase (Authentication, Hooks, Send SMS), and then the switch is turned on:
- people verify their number in Settings, Security (the screen already exists);
- a verified phone **and** a confirmed email are required for "contact verified" again.
