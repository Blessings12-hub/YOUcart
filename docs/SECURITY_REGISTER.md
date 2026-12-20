# YOUcart security register

Review started 20 December 2026, branch `security/full-review`. **This is round 1.** It is a code and settings review plus read-only checks of the LIVE database. It is **not** a penetration test and does not make the app "secure" or "legally compliant". Severity is my judgement; please verify.

Status: **Fixed in branch** (needs review, merge and in some cases a deploy) · **Open** (needs you) · **Not yet reviewed**.

## Findings

| ID | Sev. | Finding | Evidence | Proposed fix | Status |
|---|---|---|---|---|---|
| S-01 | High | The GitHub repo is **public**, `main` has **no branch protection**, and secret scanning, push protection and Dependabot security updates are all **off**. Anyone can read migrations, edge function code and these notes. Nobody is forced to review a change to `main`. | `gh api repos/Blessings12-hub/YOUcart`: `private:false`, scanning `disabled`; `branches/main/protection`: 404 | In GitHub, Settings: turn on secret scanning + push protection, protect `main` (require pull request, require checks, no force push). Decide whether the repo should be private. | **Open** (owner, GitHub settings) |
| S-02 | High | Leaked-password protection is OFF in Supabase Auth. | Supabase security advisor `auth_leaked_password_protection` on LIVE | Turn it on (Auth settings; may need a paid plan, I am not certain). | **Open** (owner) |
| S-03 | High | Sign-in bursts from one internet address are refused (HTTP 429) after a few; real users on shared mobile networks may be locked out. Found in the load test on TEST. LIVE limits not read. | `docs/LOAD_TEST_K6.md` run 2: 6,109 of about 6,198 sign-ins refused | Check Auth > Rate Limits on LIVE; raise sign-in limits enough for shared addresses while keeping CAPTCHA on. | **Open** (owner) |
| S-04 | Medium | Notification and retention workers are locked by one shared secret compared with a normal `!==`, so response time can leak how many characters matched. A leaked secret can run deletion jobs. | `retention-worker/index.ts`, `send-notifications/index.ts` | Constant-time comparison (done). Rotate the secrets if they were ever shared. Consider a separate secret per job (still open). | **Fixed in branch**, needs redeploy of both functions. Test: `secret.test.ts` |
| S-05 | Medium | Two browser-facing functions allowed **any** website to call them (`Access-Control-Allow-Origin: *`): `support-assistant`, `verification-document-url`. Both require a sign-in token, so this is defence in depth, not an open door. | `index.ts` of both | Allow only the live site, the test site and local development; extra sites through the `ALLOWED_ORIGINS` secret. | **Fixed in branch**, needs redeploy. Test: `cors.test.ts`. **Check the web app after deploying.** |
| S-06 | Medium | Build tools have known vulnerabilities: 26 in `npm audit --omit=dev` (20 moderate, 6 high): `tar`, `expo-router`, `image-size`, `postcss`, `query-string`, `decode-uri-component`. `npm audit fix` failed on a peer dependency conflict and I did not force it. These are mostly build-time packages, not code that runs on a visitor's phone, but I have not proven that for each one. | `npm audit` output | Upgrade Expo / expo-router in a separate, tested change. Weekly Dependabot pull requests added (below). | **Open**; Dependabot config **added** |
| S-07 | Medium | Seven public views run with the creator's rights (`SECURITY DEFINER` views): `public_listings`, `public_listing_details`, `public_seller_profiles`, `public_businesses`, `public_business_branches`, `public_business_catalogues`, and one more. The Supabase advisor flags this as an error. In this design it is deliberate (tables deny all direct access; views expose only public columns), but a wrong column added to a view would leak it at once. | Advisor `security_definer_view`, LIVE | Keep, but add a test that lists each view's columns and fails if a private column appears. | **Open** |
| S-08 | Medium | A file's start is checked for the right type, and PDFs are refused if they contain scripts. This is **not** antivirus. Photos are checked by file header only. No quarantine. | `verification-document-url/index.ts` (own comment says so), `media-scan` | Add a real scanner (for example ClamAV on a small server, or a scanning service) and keep new files hidden until scanned. Needs a decision on cost and where it runs. | **Open** (owner approval) |
| S-09 | Low | GitHub Actions are referenced by tag (`@v4`, `@v1`), not by commit SHA, in 4 actions across 7 workflows. | `.github/workflows/*.yml` | Pin to SHAs. I could not look up the SHAs (this session can only reach the YOUcart repo), and I will not guess them. Dependabot (added) will propose updates once pinned. | **Open** |
| S-10 | Low | `pg_net` extension is installed in the `public` schema. | Advisor `extension_in_public` | Move to the `extensions` schema in a tested migration. | **Open** |
| S-11 | Low | 28 `SECURITY DEFINER` functions can be run by signed-out visitors. I read the list: all are search, public listing, legal text or lookup helpers, and `report_client_error` (limited to 500 new crash rows an hour, so it cannot flood the table but a bot could fill the quota and hide real crashes). | LIVE query | Keep. Add a test that this list does not grow unnoticed. | **Open** |
| S-12 | Info | All 138 public tables have RLS on. 597 definer functions, **all** have a fixed `search_path`. 80 tables have RLS with no policy (deny-all by design). Storage: 4 private buckets (identity, business, dispute, support evidence) are not public, with size and type limits; public buckets are only `avatars` and `listing-images`. | LIVE queries | None. | Checked |
| S-13 | Info | `.env` was committed in November (an example file with only the public anon key, since removed). `eas.json` contains the Supabase **anon** keys of LIVE and TEST (public by design, role checked as `anon`). No service-role key, `sb_secret_`, GitHub token or private key found in the current files or in history, by pattern search only. | grep of tree and history | Pattern search can miss things. Turn on GitHub secret scanning (S-01). | Checked |
| S-14 | Info | `google-services.json` holds a Firebase `current_key`. Firebase client keys are normally public but should be restricted to the app in Google Cloud. | file | Restrict the key to the Android app ID and the Firebase services in use. | **Open** (owner) |

## Round 2: Phase 1 (database and backend)

| ID | Sev. | Finding | Evidence | Proposed fix | Status |
|---|---|---|---|---|---|
| S-15 | Medium | Any signed-in person could read every profile's `account_state`, `seller_status`, `deleted_at`, terms columns, and every business row including unpublished ones and their owners. | LIVE: `pg_policies`, column grants | Migration 0097: those profile columns are no longer directly readable; own status through `my_profile_status()`, staff through `staff_account_states()` (needs staff role and two-step sign-in). Businesses readable only when published, or you own/belong to it, or you are staff. App updated (4 places). Test: `profile_business_privacy.sql`. Business `owner_id`/`verification_status` of **published** businesses are still readable. | **Fixed in branch**; applied to LIVE after merge. **Older Android builds read these columns directly and will fail on the account hub until updated.** |
| S-16 | Info | Probe test: a signed-in person with no role, no business and no orders called all signed-in-callable `SECURITY DEFINER` functions with made-up arguments. Every staff, finance, trust, verification and business function **refused**. Only 29 answered, and by name and returned data all are own-account, public-setting or self-service functions (cart, notification settings, own fees, own application draft, and so on). I did not read all 29 bodies. | `supabase/tests/no_role_function_probe.sql`, run on a local database built from every migration | The test now runs in CI and fails if a new function answers a role-less person, or if the list of functions a signed-out visitor may run grows. Checked by adding a leaky function: the test caught it. | **Done** (test added) |
| S-17 | Info | Direct table writes: signed-in users hold write rights only on `categories`, `locations`, `platform_settings`, `prohibited_terms` (all restricted by policy to moderator or tech admin) and delete rights on their own favourites, blocks, alerts, saved searches, draft listings and listing images. `listings` has insert/update policies but **no** insert/update grant, so price and status cannot be changed directly; changes go through functions. | LIVE grants and policies | None. | Checked |

## Round 3: Phase 2 (sign-in and account security)

| ID | Sev. | Finding | Evidence | Proposed fix | Status |
|---|---|---|---|---|---|
| S-18 | Medium | A technical admin could give **themselves** any role or permission (`grant_admin_role`, `grant_staff_permission` accepted any person). | `0003_functions_and_triggers.sql`, `0035_media_followups.sql` | Migration 0098: you must name someone else. Test: `no_self_granted_staff_power.sql`. | **Fixed in branch**; applied to LIVE after merge |
| S-19 | Medium | One technical admin can appoint **anyone else** (including another technical admin) with no second approval. A table for approvals exists but is not wired to appointments. | `grant_admin_role` body; `admin_approvals` unused for it | Decide a rule (for example, a second technical admin must approve technical admin and finance appointments) and I will build it. | **Open** (owner decision) |
| S-20 | Medium | Staff actions need a two-step sign-in (`aal2`) session, but not a **recent** one: a long-lived staff session can keep doing sensitive things. | `has_staff_role`, `is_staff` | Add a "verified in the last N minutes" check for the most sensitive actions (appointing staff, changing switches, opening identity documents). Needs a decision on N and a change to every test helper. | **Open** |
| S-21 | Medium | On LIVE, 10 of 12 staff accounts have a verified authenticator. The other 2 cannot use staff powers (the database refuses without the second step), but they should enrol. | `auth.mfa_factors` vs `admin_roles` on LIVE | Staff Tools, Team: ask those two to enrol. Optionally show a banner to staff without a factor. | **Open** (owner) |
| S-22 | Low | Phone sign-up said "This number already has an account", letting someone test which numbers are registered. | `app/(auth)/phone.tsx` | Neutral wording (done). Supabase's own response can still differ for someone who calls its API directly; CAPTCHA and rate limits are the defence there. | **Fixed in branch** (app wording) |
| S-23 | Info | Not verifiable from here: whether CAPTCHA is checked on Supabase's side, OTP and SMS rate limits, redirect URL allow-list, token lifetime, password rules, confirm-email setting. The app sends the CAPTCHA token and the SMS spend guard exists (0074), but the dashboard settings decide. | cannot read Auth config via the tools I have | Owner checks the list in `docs/SECURITY_SETTINGS.md`. | **Open** (owner) |
| S-24 | Info | Verified in code: password change and reset end other sessions; email and phone changes use Supabase's confirm flow; account deletion exists; staff checks fail closed without the second step. | code review | None. | Checked |

## Not yet reviewed (round 3 and beyond)

Honest list of what this round did **not** do:
- Phase 1 (rest): the bodies of the 29 self-service functions were not read one by one; order, message and address isolation is covered by the existing tests (`orders.sql`, `rls_policies.sql`, `business_hub.sql`, `notifications.sql` and others) plus the new notification and profile checks, not by a fresh full audit; migrations were tested on a fresh local database, and checked against LIVE only through read-only queries.
- Phase 2 (rest): OTP and CAPTCHA behaviour tested against a live Auth server, mobile deep-link handling on a phone.
- Phase 3: real cross-account storage path tests against a running project.
- Phase 4: `media-scan` and `support-assistant` abuse limits in depth; the "static worker secret" redesign (for example signed, short-lived calls).
- Phase 5: each staff role tested live.
- Phase 6: price, commission, stock concurrency and duplicate-request tests (some exist in `supabase/tests`; I have not run new concurrency tests).
- Phase 7: limits for listings, messages, reviews, reports, uploads and imports.
- Phase 8: Vercel deployment protection and environment variables; separate dev/test/live credentials; static analysis (SAST) and secret scanning in CI.
- Phases 9 and 10: see `docs/ZAMBIA_LAW_CHECK.md` and `docs/LEGAL_DATA_MAPPING.md`. These need a Zambian lawyer. No retention rules were decided here.
- Phase 11: DAST, penetration test and backup restoration test. A penetration test needs an experienced human and your written permission.

## Settings only you can change

- GitHub: secret scanning, push protection, Dependabot alerts, branch protection on `main`, review requirement (S-01).
- Supabase Auth: leaked-password protection, rate limits, CAPTCHA, token lifetime, refresh token reuse (S-02, S-03).
- Supabase Edge Functions: after merging, redeploy `retention-worker`, `send-notifications`, `support-assistant`, `verification-document-url`. Optionally set `ALLOWED_ORIGINS` if you add a custom domain.
- Google Cloud: restrict the Firebase key (S-14).

## Production readiness

**Not ready to call "secure".** The database design looks careful (RLS everywhere, fixed search paths, private buckets). The open items above, a real file scanner, the unreviewed phases, an outside penetration test and the legal review must be done first.
