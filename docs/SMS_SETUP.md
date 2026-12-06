# Text message (SMS) codes with BulkSMS

**State of the code:** written and unit tested (`supabase/functions/send-sms/logic.test.ts`). **Never run against the real BulkSMS or the real Supabase hook.** Real delivery on MTN, Airtel and Zamtel still has to be proven (test list at the bottom).

## What this does (plain version)
1. A signed-in person opens **Settings, Security, Phone number**, types their number and asks for a code.
2. Supabase Auth makes the code and checks it. We never make a second code.
3. Supabase calls our **send-sms** function (the "Send SMS hook"). It checks the signature, checks the master switch, then asks BulkSMS to send the text.
4. The person types the code. The number is now verified and linked to **the account they are already in**.

## The switch (your safety button)
**Staff tools, Switches, "Confirm phone numbers by text message"** is OFF by default.
- **Off:** nothing is ever sent, even if someone calls Supabase directly. No credit is used.
- **On:** codes are sent and **each one uses paid credit**.
Tip: turn it on, test, turn it off.

## How to turn it on (do the TEST project first, LIVE later)
1. **BulkSMS account.** Log in at bulksms.com. Make an **API token**: in your account settings look for "API tokens" (BulkSMS may word it a little differently). Copy the **Token ID** and the **Token secret**. Keep them private. Do not send them to me or put them in GitHub.
2. **Credits.** Check you have credits for Zambia. Send 1 test text from the BulkSMS website to your own phone first to see the price and that it arrives.
3. **Sender name (optional, can come later).** Ask BulkSMS support what they need to show "YOUcart" as the sender in Zambia. Networks may want it registered (can take 1 to 2 weeks and business papers). Until then, leave the sender secret out; texts then show BulkSMS's own number.
4. **Deploy the function.** GitHub, **Actions**, **Deploy the SMS sender**, **Run workflow**, choose **test**. (It needs the `SUPABASE_ACCESS_TOKEN` GitHub secret, which already exists for the database test.)
5. **Add secrets.** Supabase (the TEST project), **Edge Functions, Secrets**, add:
   - `BULKSMS_TOKEN_ID`
   - `BULKSMS_TOKEN_SECRET`
   - `BULKSMS_SENDER` (only when approved, at most 11 letters or digits, e.g. `YOUcart`)
6. **Connect the hook.** Supabase, **Authentication, Hooks, Send SMS**: choose **HTTPS**, URL `https://dknmyaemcbrkhxvxcpgb.supabase.co/functions/v1/send-sms` (live: `https://dbjyvwmrlijibsxtzjuz.supabase.co/functions/v1/send-sms`). Generate the secret, copy it, save the hook, then add it as the Edge Function secret `SEND_SMS_HOOK_SECRET` (it starts with `v1,whsec_`).
7. **Phone sign-in.** Authentication, Sign In / Providers, **Phone**: enabled.
8. **Limits.** Authentication, Rate Limits: keep SMS sends low (plan: 5 per hour), code length 6, expiry 300 seconds. Keep **CAPTCHA on** (TURNSTILE_SETUP.md).
9. **Switch on for the test.** Staff tools, Switches, turn on **Confirm phone numbers by text message**.
10. **Try it** with the checklist below, then turn the switch off if you are not ready.

## Careful before LIVE (read this)
- **People who already have phone accounts.** Numbers saved while codes were off were marked confirmed by Supabase without proof (see PHONE_ACCOUNTS.md). With the switch on, the app trusts that mark, so those numbers look verified when they are not. Clearing the mark is a database job, but I am **not sure** whether Supabase would then stop those people signing in with their password. Test it on the TEST project with a phone-only test account **before** touching LIVE. Tell me how many phone-only accounts exist and I will help decide.
- **Hook and provider.** I have not confirmed whether Supabase needs anything else in the Phone provider settings once the hook is on. If the test shows "unable to send", check Supabase Auth logs first.

## What the code deliberately does
- Sends only to Zambian mobile numbers (+260 5, 7 or 9). Anything else is refused before it can cost money.
- Logs only the last 4 digits and the kind of failure. Never the code or the token.
- Out of credit or a bad token shows the person a calm message, with no details.
- One text: "Your YOUcart verification code is 123456. It expires in 5 minutes. Do not share this code with anyone."
- BulkSMS's reply says accepted, not delivered. Delivery reports are **not recorded yet**.
- The BulkSMS request shape (address, login, fields, the credit-error code) is written from public descriptions and may need a small fix after the first real test.

## Not yet proven (do before switching on for the public)
Real text on MTN, Airtel and Zamtel; sender name shown; wrong and expired code; resend countdown; rate limit; CAPTCHA; out of credit; BulkSMS down; a number already linked to another account; email sign-in and password reset still work; price per text.
