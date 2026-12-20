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

## Not yet reviewed (round 2 and beyond)

Honest list of what this round did **not** do:
- Phase 1: a table-by-table check that one customer or seller cannot read another's rows; policy review of all 597 definer functions' internal checks. (Existing test suite covers a lot, but I have not re-audited it.)
- Phase 2: OTP and CAPTCHA behaviour tested live, mandatory MFA for staff, account enumeration, deep links and redirects.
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
