# Delivery department: final report

Written 2026-12-26. Status: **built and tested automatically; not run on phones; not on LIVE; everything switched OFF.** None of it is production ready yet, and this report says why.

## What was built (all behind switches that are OFF)
| Milestone | PR | Migration | What |
|---|---|---|---|
| 0 | #156 | none | Plan and read-only assessment (`docs/DELIVERY_PLAN.md`) |
| 1 | #157 | 0099 | Delivery admin role, companies (apply, review), audit trail, three switches |
| 2 | #158 | 0100 | Drivers: registration with private documents, manager approval, areas, vehicles, availability |
| 3 | #159 | 0101 | Three-party pricing engine (seller / YOUcart commission / delivery company), zones and rates, frozen allocation per order |
| 4 | #160 | 0102 | Jobs: queue, claim, assign, accept/reject, reassign, cancel, tracking |
| 5 | #161 | 0103 | Secure collection and delivery codes, proof photos, lockout, failed-try log |
| 6 | #162 | 0104 | Failed attempts, incidents and disputes, append-only ledger with reversals, settlements (records only) |
| 7 | #163 | none | App screens: driver, company manager, delivery admin, buyer/seller |
| 8 | this PR | none | Security register S-46 to S-51, this report |

Example from the brief (seller K100, YOUcart K10, delivery company K30, buyer pays K140) is an automatic test and passes.

## Tests and results
- Database: a test file per milestone (`supabase/tests/delivery_*.sql`) in the full suite. Full suite "All migrations and tests passed." after each milestone. GitHub checks on every PR: success, 0 failures (13 checks).
- App: type-check clean; 480 logic tests pass (includes `deliveryDept.test.ts`).
- Covered: company isolation, driver sees only own jobs, no phone numbers shown, rate limits, direct table writes refused, code expiry, single use, replacement, lockout, no bypass of verification, delivery needs a photo, failed attempts and retries, damage needs a photo, ledger cannot be edited or deleted, nothing posted twice, reversals, refund of already-paid money netted off the next settlement, a ledger row cannot sit in two settlements.

## Staging evidence (honest)
- TEST project (`dknmyaemcbrkhxvxcpgb`): migrations 0099 to 0104 are applied (by the GitHub workflow), all 7 new core tables have row security on, no new delivery function can be run by signed-out visitors, and the delivery switches are all 0. Checked read-only on 2026-12-26.
- **Not done:** an end-to-end run on TEST with real accounts, and any run on physical devices. No screenshots exist. These need you (two phones, test accounts, a seller and a buyer, a driver, a manager and a delivery admin with two-step sign-in).

## Not built or not verified
- QR code is created but not shown or scanned; codes are typed.
- Delivery admin screens for editing zones and rates (use the database functions for now).
- Seller price preview screen (the function `pricing_preview` exists).
- Masked buyer-driver calling; drivers see no phone numbers.
- Map or GPS tracking of company drivers.
- Ledger for collection orders (no delivery company involved).
- Real payment: nothing moves money. Provider support for split payments is unknown. Ask the provider in writing.
- Driver company selection needs a pasted company code.
- Older own-rider PIN (4 digits, plain text) not upgraded (S-47).
- Load test of the new tables; antivirus on driver documents; retention rules for driver documents.

## What is genuinely production ready
Nothing yet. The closest are the pricing engine and ledger arithmetic, which are well tested on a copy of the database, but even those have not seen real data or real money flows.

## To get to a first real launch (suggested order)
1. Merge nothing else; on TEST turn on the department switch only, run the full flow with phones, send me what breaks.
2. Zambian lawyer: driver documents, GPS, settlements, terms for delivery companies.
3. Ask the payment provider about split payments.
4. Only then a LIVE migration go-ahead (0099 to 0104 together, in order), then switches one at a time: department, pricing, and last (if ever) settlement.
