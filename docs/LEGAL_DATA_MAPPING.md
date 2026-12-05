# Legal and data mapping

Purpose: every statement in the in-app legal documents (Terms, Privacy Notice, policies, agreements) should be traceable to something the system really does, and every piece of personal data the system really holds should be traceable to a statement in the Privacy Notice. This file is the checklist. Update it in the same change whenever data collection, retention or the legal text changes.

How it was made: from the migrations in `supabase/migrations/` (table names and what `account_delete`, the purge functions and the retention settings do). It has **not** been checked against a live database, and it is **not legal advice**. The legal wording itself has not been reviewed by a Zambian lawyer.

Where the legal text lives: table `legal_documents` (migration 0056). Each change is a new version; old versions stay readable; acceptances are in `legal_acceptances`.

## 1. Data inventory

"Deleted with the account" means `account_delete()` (migrations 0037 and 0057). "Retention" values marked (setting) can be changed in `platform_settings`.

| Data | Where it is stored | Who can read it | Why we hold it | Retention | When the account is deleted |
|---|---|---|---|---|---|
| Email, mobile number used to sign in | Supabase Auth (`auth.users`) | The person; platform administrators of the Supabase project | Sign-in, security notices | While the account exists | Cleared and sign-in switched off (0037) |
| Display name, about line, photo, area | `profiles` | Other users (public profile) | Show who is selling/buying | While the account exists | Name becomes "Deleted user"; details cleared |
| Private telephone number | `profile_contacts` | The person; officers only through the verification overview (audited) | Seller verification calls, order contact | While the account exists | Deleted (0057) |
| Saved delivery addresses | `saved_addresses` | Only the person (no staff) | Checkout | While the account exists | Deleted |
| Favourites, saved searches | `favourites`, `saved_searches` | The person | Convenience | While the account exists | Deleted |
| Browsing history | `listing_views` | System; the person's own recent items | Recently viewed, recommendations | 90 days (purge job) | Deleted |
| Notification settings, push tokens, notifications | `notification_preferences`, `push_tokens`, `notifications`, `notification_deliveries` | The person; system | Sending the notices the person asked for | Read: about 90 days; all: 365 days (purge job) | Settings, tokens and notifications deleted |
| Marketing choice | `marketing_consents` | The person | Only send marketing to those who opted in | Until changed | Deleted (0057) |
| Invite code and who invited whom | `referral_codes`, `referrals` | The person | Invite programme | While the account exists | Code deleted (0057). Referral rows: **to confirm** |
| Listings, photos, listing events | `listings`, `listing_images`, `listing_status_events`, `listing_image_flags` | Public (active listings); staff for review | The marketplace | While the listing exists; history kept for disputes | Kept under the deleted-user name (**to decide** whether active listings should be removed) |
| Chats | `conversations`, `messages` | The two people; staff only through a report or dispute | Buying and selling conversations | Kept for disputes and safety | Kept under "Deleted user" |
| Orders and their history | `orders`, `order_events`, `order_fee_snapshots`, `deliveries`, `delivery_events` | Buyer, seller, staff handling a dispute | Records of the trade | Kept for disputes and the law | Kept under "Deleted user" |
| Delivery location points | `delivery_locations` | Parties to that delivery | Live tracking, when switched on | 7 days (setting `retention.delivery_locations_days`) | Same job |
| Reviews | `reviews` | Public | Trust | Kept | Kept under "Deleted user" |
| Reports, disputes, appeals, evidence | `reports`, `disputes`, `dispute_evidence`, `appeals` | Staff handling them; the parties | Safety, fairness | Kept while needed | Kept |
| Support tickets and attachments | `support_tickets`, `support_messages`, `support_attachments` | The person; support staff | Help | Closed tickets kept; attachment retention **to decide** | Kept |
| Crash reports | `client_errors` | Technical staff | Fixing the app | 30 days (purge job) | Same job |
| Rate-limit records | `rate_limit_log` | System | Abuse prevention | 2 days (purge job) | Same job |
| Seller application answers | `seller_applications` | The applicant; assigned officers | Verifying sellers | Kept as the verification history | Kept |
| Seller ID number, residential address | `seller_application_private` | Officers (each look audited) | Verifying sellers | Cleared from rejected or closed applications after the rejected-documents period (30 days, setting) by `retention_scrub_applications` (0057) | Cleared immediately (0057) |
| Seller and business documents (ID photos, selfie, proof of address, registration papers, permits) | `verification_documents` + private storage buckets | Officers through short-lived links (second sign-in step, audited) | Verifying sellers and businesses | Rejected or withdrawn: 30 days (setting). Approved: 365 days (setting). Closed account: put on the same clock. File deletion is done by the `retention-worker` Edge Function | Put on a 30-day clock at most (0057) |
| Call records (who was called, number, outcome, notes) | `verification_contact_checks` | Support officers only (each look audited) | Proof the identity call happened | **Not purged yet. Decision needed.** The table is write-once, so numbers in it are not scrubbed by the jobs | Kept |
| Independent checks, interviews, decisions | `seller_application_checks`, `business_application_checks`, `verification_interviews`, `verification_events` | Officers | Proof of how a decision was made | Kept as the verification history | Kept |
| Business details, directors, beneficial owners, permits, branches | `business_applications`, `business_application_parties`, `_permits`, `_branches`, `businesses` | Officers; public business page shows only the public shop details | Verifying businesses | Kept as history | Not tied to a personal account deletion (**to decide** for directors' personal details) |
| Business TPIN, representative ID number and telephone | `business_application_private` | Officers | Verifying businesses | TPIN and ID number cleared from rejected or closed applications after 30 days (0057) | TPIN, ID number and phone cleared (0057) |
| Legal acceptances | `legal_acceptances`, `seller_agreement_acceptances` | The person (their own list) | Proof of which version was accepted and when | Kept | Kept (needed as proof) |
| Audit trail | `audit_logs` | Staff with the right role | Accountability | Kept | Kept |
| Staff-only data (staff birthdays, votes, permissions) | `staff_*` tables | Staff | Running the team | Birthday access logs 90 days | Not a user-account matter |

## 2. What each legal statement relies on

| Statement in the documents | What makes it true | How it is checked |
|---|---|---|
| YOUcart does not hold or move money; buyers and sellers pay each other directly | `platform_settings` key `payments.enabled` is `0`; no wallet or escrow tables; the app has no escrow wording | Not tested by a script. The tests for payments assume it is off. **Reconfirm before switching `payments.enabled` on and update the Terms first.** |
| Listing review depth: checklist, proof of ownership, call/message checks, seller risk events, second reviews and audits | Migrations 0063 and 0064; see `docs/MODERATION.md` | `supabase/tests/moderation_depth.sql`. **Proof replies, call-check notes and risk events are personal data and have no retention period yet** (add one with the lawyer) |
| Every listing is reviewed | Setting `moderation.review_every_listing` (migration 0053) | `supabase/tests/review_every_listing.sql` |
| Sellers are telephoned and checked before approval | Migration 0055 guards | `supabase/tests/seller_onboarding.sql` section 15 and `business_verification.sql` |
| Documents and call notes are seen only by officers and every look is recorded | Roles, second sign-in step and `write_audit` in 0023, 0055 | `seller_onboarding.sql` |
| Retention periods | `purge_expired_data`, `purge_old_*`, `run_retention_jobs`, settings | `supabase/tests/retention_and_deletion.sql` tests the new parts. **The schedule itself has not been run in production** (see `SCHEDULED_JOBS.md`) |
| Deleting an account removes the listed data | `account_delete` | `retention_and_deletion.sql` |
| Terms and Privacy are accepted and re-asked after a change | `legal_pending`, `legal_accept`, app gate in `mobile/app/_layout.tsx` | `supabase/tests/legal_documents.sql` for the database side. The app gate has been type-checked only, not tried on a phone |
| Delivery is by the appointed delivery partner | `deliveries.provider` limited to `zedmarket` or `partner` (0058) | `supabase/tests/own_delivery_only.sql` |
| Marketing is optional and off by default | `marketing_consents`, `marketing_consent_get/set` | `legal_documents.sql`. **Nothing sends marketing yet**, so nothing reads this table; any future sender must respect it |

## 3. Open items for a decision or a lawyer

- Company name, registration number and contact details are **not** in the documents because they have not been given. Add them when known (new version).
- Whether call-record numbers and notes may be kept indefinitely, or must be scrubbed after a period.
- Whether active listings, referral rows and support attachments should be removed when an account is deleted.
- How long proof-of-ownership replies, call or message check notes and seller risk events may be kept, and whether sellers must be told when a staff member views their phone number (each view is recorded in the audit log).
- Whether directors' and owners' personal details in business applications need their own retention rule.
- The legal wording of every document, including the Zambian data protection obligations (which law sections apply, breach notification, the right to complain), is for a Zambian lawyer to confirm. The documents deliberately avoid citing section numbers.
- Delivery partner: its name, its terms and what personal data it may keep.
- Marketing: if messages are ever sent, which channels, and how unsubscribing works.
- Conversations with users (staff cases, complaints and help tickets): how long the messages, closing notes and the "who started it / who took it" record may be kept. Nothing is deleted today except by the account-deletion rules. Needs a Zambian lawyer.
- The AI help chat sends what a person types (up to 12 short messages, never stored by us) to Google's Gemini API to get a reply. The privacy notice must say so, and the lawyer should confirm whether that counts as sending data abroad. Phone-number-like digit strings are stripped before sending, but that is only a guard rail.
- Support phone numbers are set by staff in Staff tools and shown to every signed-in user.
- The check that stops staff asking for passwords, codes or card details is a guard rail (it catches common wording), not a guarantee.
