# Security settings to check in Supabase (only you can do these)

These settings live in your Supabase dashboard, not in the code. I cannot change them from here. Menu names change over time, so if you cannot find one, use the search box in the dashboard or look at Supabase's own docs. I may be wrong about exact names.

Open your project, then the **Authentication** section of the left menu.

| Setting | What to do | Why |
|---|---|---|
| Leaked password protection | Turn ON (look under Sign In / Providers, or Attack Protection). It may need a paid plan: check. | Blocks passwords that appear in known leaks |
| Minimum password length | Set to 8 or more (the app also asks for 8) | Short passwords are easy to guess |
| Confirm email | Keep ON | Stops fake sign-ups with other people's emails and hides which emails already have accounts |
| Rate limits | Look at the Rate Limits page. Keep sign-in, sign-up and password-reset limits low | Slows bots that guess passwords |
| CAPTCHA | Turn on (hCaptcha or Cloudflare Turnstile) when you can | Stops bots on sign-up, sign-in and reset |
| Email link / code expiry | Keep short, about 1 hour or less | A stolen reset link stops working |
| Two-step sign-in (MFA) | Already used for staff. Make sure every staff account has it | A stolen staff password alone is not enough |
| Redirect URLs | Only list your real app and website addresses | Stops reset links being sent to other sites |

## Keys
* The "anon" key may be in the app. It is public by design.
* The **service_role** key must never be in the app, in GitHub, or in any screenshot. If it ever leaked, rotate it in the dashboard (Project Settings, API) straight away.

## People
* Give staff roles to as few people as possible, and remove them when someone leaves (Staff tools, Team).
* Staff should use a strong, unique password and an authenticator app.
* Be careful with links or messages asking staff to sign in or share a code.

## Before launch
Ask an experienced person to try to break in (a penetration test). The checks I ran were a code and settings review, not an attack test.
