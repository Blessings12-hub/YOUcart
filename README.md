# YOUcart

Buy. Sell. Deliver. A marketplace for Zambia, starting in Lusaka.

This repo is the working build of the plan in `ZedMarket_Business_Blueprint.pdf`. The blueprint says to build the marketplace first, then delivery, then business tools, so the code follows that order.

`docs/DIRECTIVE_PROGRESS.md` shows where each development module stands. `docs/SCHEDULED_JOBS.md` lists work that needs a timer. `docs/BLUEPRINT_TRACKER.md` lists every item in the blueprint and says whether it is built, only in the database, planned, or waiting on a decision.

## Honest status

The marketplace, orders, chat, business hub, trust and verification, notifications, support and analytics are built, and the web version is deployed. Money and delivery features are built but switched off (`docs/MONEY_AND_DELIVERY_SWITCHES.md`).

**Tested so far:** every database migration and every security test file runs in GitHub Actions on each change; the whole app typechecks and the logic tests pass; the web version builds. **Not tested yet:** the app on real phones, on Airtel and MTN connections, and the full journeys listed in `docs/LAUNCH_CHECKLIST.md`. Nothing here is a release until that checklist is done.

Two databases exist: LIVE (real people) and TEST (practice data). Test only on TEST. See `docs/ENVIRONMENTS.md`.

## Layout

```
supabase/
  migrations/   run in order, 0001 upward (every file in the folder, in number order)
  functions/    Edge Functions: media-scan, retention-worker, send-notifications, send-sms,
                support-assistant, verification-document-url
  tests/        one .sql file per area; each rolls itself back. tests/local/run.sh runs them all
mobile/
  app/          screens (Expo Router)
  src/          domain logic (plain, tested), Supabase calls, shared components
  eas.json      phone build profiles: preview = TEST app, production = LIVE app
docs/           setup guides, checklists and notes (start with docs/LAUNCH_CHECKLIST.md)
.github/workflows/  CI, test-database update, SMS function deploy, retention jobs, release
```

## Setup (a new Supabase project)

1. Create a project at supabase.com.
2. Load the database structure. Easiest: let GitHub do it (`docs/ENVIRONMENTS.md`, "Update the TEST database"). By hand: in the SQL editor run every file in `supabase/migrations/` in number order and stop at the first error.
3. Check the security tests. They run in GitHub Actions on every pull request ("Migrations and security tests"). To run them yourself: `DATABASE_URL=postgres://postgres@localhost:5432/postgres supabase/tests/local/run.sh` on a throwaway PostgreSQL 15 or 16 server. `docs/TESTING.md` explains more. If a test fails, a security rule is wrong; do not ship.
4. In Authentication: keep email sign-in on, turn on leaked-password protection and rate limits, set Site URL and redirect URLs to your web address (`docs/SECURITY_SETTINGS.md`).
5. Deploy the Edge Functions you use (`docs/SMS_SETUP.md`, `docs/EMAIL_SETUP.md`, `docs/SCHEDULED_JOBS.md`). `send-notifications` is deployed with JWT checking off because a scheduler calls it with a secret; the others keep it on.
6. In `mobile/`, copy `.env.example` to `.env` and fill in the project URL and the anon (public) key. Never put the service-role key in this file.
7. From `mobile/`:
   ```
   npm install
   npx expo start
   ```
   Checks before any change is merged: `npm run typecheck`, `npm test`, `npx expo export --platform web`.

## First admin

Staff accounts need an entry in `admin_roles`, and admin actions require two-factor sign-in. Sign up normally in the app, enrol two-factor on that account, then in the SQL editor:

```sql
insert into public.admin_roles (user_id, role)
values ('<the user id from Authentication > Users>', 'tech_admin');
```

This is the only time you write to that table by hand. After that, roles are granted through the audited functions.

## Web version (Vercel)

The Vercel project `youcart-mobile` builds from `main` (`mobile/vercel.json`): `npx expo export --platform web && node scripts/pwa-inject.mjs`. Production (`main`) uses the LIVE database; every preview link uses TEST. Variables are listed in `mobile/.env.example`.

## Phone apps and releases

Builds are made with EAS (`mobile/eas.json`). Before the first build you must run `eas init` once (it fills `extra.eas.projectId` in `mobile/app.json`, which is empty today). Steps: `docs/LAUNCH_CHECKLIST.md` and `docs/PUSH_AND_PHONE_SETUP.md`. Versioned releases: `docs/RELEASING.md`.

## Things only the business can decide

The real prohibited-goods list, the numbers in `platform_settings`, the legal documents, the SMS provider, and approval from Yango before any delivery integration. Full list in `docs/BLUEPRINT_TRACKER.md`.

## Rules this code follows

- No customer money is held. Payments are records of what an approved provider confirms.
- Drivers' details and live location come only from a provider, are shown only while a delivery is active, and are deleted on a schedule.
- No ETA is shown unless a source supplied it, and it is labelled an estimate.
- Secrets stay on the server. The app only has the public anon key.
