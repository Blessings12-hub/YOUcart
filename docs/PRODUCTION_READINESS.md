# Production readiness assessment (security round, December 2026)

This is my honest view, not a certificate. I have not done a penetration test and I am not a lawyer. Numbers and legal section references should be verified.

## Verdict
**Not ready for a public launch yet.** The database and server rules are strong and well tested. The blockers are owner settings and legal steps, not code.

## What is in good shape (tested)
- Every public table has row-level security; deny by default. 597 server functions all fix their search path.
- Staff power: role boundaries test, no self-appointment, second sign-in step required, revocation immediate.
- Profiles and business details are no longer readable by every signed-in person.
- Money: buyers cannot write orders, payments, refunds or fee settings (tests). YOUcart holds no customer funds.
- Rate limits proven by test. Race checks (11 scenarios) pass in CI.
- CI on every change: database tests, app tests, build, secret check, package audit, CodeQL.

## Must do before launch (owner)
1. GitHub: protect `main`, turn on secret scanning and push protection (S-01). Make "Secret check" required.
2. Supabase Auth: leaked-password protection, rate limits, CAPTCHA, shorter token life (S-02, S-03, S-23, S-38).
3. Vercel: remove the unused database secret keys from production (S-41).
4. LIVE database size and connections: 60 connections failed under 1,000 simultaneous visitors on TEST (S-36). Upgrade, and cache public pages.
5. Deploy the updated server functions to LIVE (S-04, S-05, S-26, S-30).
6. Two staff accounts without a second sign-in step (S-21).
7. Upload scanning: decide on real antivirus/quarantine or restrict public uploads (S-08).
8. Uptime and error alerts (S-37).

## Legal (needs a Zambian lawyer)
Register with the Data Protection Commissioner; name a data protection officer; breach procedure (draft in `docs/BREACH_RESPONSE.md`); privacy notice and terms review; age rules; overseas hosting rules; seller and business agreements; refund, cancellation and complaints wording. See `docs/ZAMBIA_LAW_CHECK.md` and `docs/LEGAL_DATA_MAPPING.md`.

## Not yet done
- Penetration test by a qualified person with your written permission.
- Dynamic scan of the running TEST site and a backup restore drill.
- "Download my data", sign-up age confirmation and breach register in the app (need your go-ahead; they change LIVE).
- Pinning GitHub Actions to exact versions (S-09), upgrading vulnerable build packages (S-06).

## Delivery department (added with milestones 1 to 8)
**Not production ready.** The database side is built, covered by automatic tests and present on the TEST project with every delivery switch off. Nothing from it is on LIVE. Before any switch is turned on: run it end to end on TEST with real phones, get the legal review of driver documents, decide on GPS, and ask the payment provider about split payments. The settlement switch must stay off until then. Full list in `docs/DELIVERY_FINAL_REPORT.md`.
