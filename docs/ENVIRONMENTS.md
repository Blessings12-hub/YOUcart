# Test and live: two separate databases

YOUcart has two Supabase projects. They share nothing: different data, different people, different passwords.

| | LIVE | TEST |
|---|---|---|
| Supabase project | `ZedMarket` (`dbjyvwmrlijibsxtzjuz`) | `YOUcart-test` (`dknmyaemcbrkhxvxcpgb`) |
| Used by | the real website and the store apps | preview web links, internal test builds, you and testers |
| Data | real people | practice only, safe to break or wipe |
| App label | none | red "TEST VERSION · practice data only" strip at the top |

**Rule: testing only ever happens on TEST.** Sign up with made-up emails there, place pretend orders, break things.

## How the apps know which one to use

- **Web (Vercel):** the real site (production) uses the live values. Every preview link uses the test values. (Before this change, previews used the live database. That is fixed.)
- **Phone (EAS):** `eas build --profile preview` builds the TEST app (internal testers). `eas build --profile production` builds the LIVE app. The profiles are in `mobile/eas.json`.
- **Safety net:** the app refuses to start if a test copy is pointed at the live database or the other way round, and shows a "Stopped to protect your data" screen. It checks the address it was built with and what the database says it is (`app.environment` setting, migration 0048).

## One-time setup (about 10 minutes, all from a phone browser)

1. **Load the database structure into TEST.** The test project starts empty.
   1. In GitHub, repo `YOUcart`, go to Settings, Secrets and variables, Actions, New repository secret. Add two secrets:
      - `SUPABASE_ACCESS_TOKEN`: create at supabase.com/dashboard/account/tokens ("Generate new token").
      - `TEST_DB_PASSWORD`: in Supabase, project `YOUcart-test`, Project Settings, Database, Reset database password. Copy the new password once.
   2. In GitHub, Actions tab, "Update the TEST database", Run workflow. When it is green, all migrations are in TEST.
   3. After that, it runs by itself whenever migrations change on `main`. It can only ever reach the test project.
2. **Tell the test database it is TEST.** In Supabase, `YOUcart-test`, SQL editor, run:
   `update public.platform_settings set value = '"test"' where key = 'app.environment';`
3. **Auth settings in TEST** (Authentication): set Site URL and redirect URLs to your preview web address. Leave CAPTCHA off, or use Cloudflare's published test keys.
4. **LIVE needs migration 0048 too** so it answers "live". Run `supabase/migrations/0048_app_environment.sql` once in the live SQL editor. Until then the live database simply gives no answer, and nothing is blocked.

## Staff for testing

Staff roles are rows in the database. To try staff screens on TEST, sign up on the test app, then add yourself in the TEST SQL editor the same way you did on live. Never copy real customer data into TEST.

## Things never to do

- Never put the live address or key into a `preview` build or a Vercel preview variable.
- Never run test scripts or migrations you are unsure about on LIVE first. Run them on TEST, then on LIVE.
- Never put the service-role key or the database password in the app or in `eas.json`.
