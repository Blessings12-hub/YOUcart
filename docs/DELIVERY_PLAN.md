# Delivery department and three-party pricing: report before building

Status: plan only. Nothing is built or switched on. Every money feature stays off by default and real-money settlement stays off until your provider and lawyer approve it.

## 1. What already exists (read-only check of migrations 0001/0002, 0009, 0013, 0039 to 0044, 0058, 0094)

**Reusable as they are**
- `deliveries`, `delivery_events` (timestamped status history), `delivery_locations` (GPS points, purged after 7 days), `delivery_status` list. These already carry order, buyer, seller, status, pickup and drop addresses.
- Own delivery by the seller with a buyer PIN, 5 wrong tries then locked (0039). Partner delivery request and a partner status update function (0043), both behind switches.
- Feature switches with an audit trail (`feature_switch_set`, `feature_flags`), all off by default (0042).
- Fee snapshot taken when the seller confirms an order, and a ledger of what is owed (0042). Commission by category (0094).
- Payments, payment events and refunds tables (0013) and the rule that customers pay sellers directly.
- Notifications (`notify`), push sending function, rate limiter, audit writer, business members and roles, private storage buckets with size and type limits.

**Gaps found (these need fixing, not only extending)**
1. The delivery PIN is only 4 digits, made with `random()` (not a secure source) and stored as plain text. Needs a secure generator and a stored hash, longer PIN, plus an expiring QR token.
2. Only one PIN exists (at drop-off). There is no collection PIN/QR at pickup, no failure reasons (buyer unavailable, wrong address, damaged), no reassignment and no delivery dispute.
3. The delivery fee is typed by the seller at order confirmation. There is no delivery zone, rate card, vehicle rate or company allocation. The server does not calculate it.
4. `delivery_drivers` holds one provider-supplied name per delivery. There are no delivery companies, drivers, applications, vehicles or operating areas.
5. The ledger only records commission and buyer fees owed to YOUcart. It has no seller share, delivery company share, subsidy, provider fee or refund reversal lines, and it allows updating a status (not fully immutable).
6. No proof-of-delivery photo storage, no driver notifications category, no company dashboard.
7. Staff roles are a fixed list of four (`admin_role`). Adding delivery roles there would give them reach into functions that check `is_staff()`, so the delivery department needs its own account tables.

## 2. Existing parts that need changes
- `confirm_order`: stop trusting the typed delivery fee. The server will price the order.
- `delivery_start`, `delivery_confirm_dropoff`, `delivery_view`: move to hashed PINs and the new states.
- `order_fee_snapshot` and the ledger: extend to a full allocation snapshot.
- Listing and checkout screens, order screen, seller and business pricing screens.
- Switch list (`feature_keys`) and the no-role probe and write-rights tests (frozen lists must be updated on purpose).

## 3. New parts
- Tables: `delivery_companies`, `delivery_company_members` (manager), `delivery_drivers_v2` (profile, status, vehicle, areas, emergency contact), `driver_documents` (private storage), `delivery_zones`, `delivery_rates` (by zone and vehicle), `delivery_jobs` (assignment history, accept/reject), `delivery_tokens` (hashed PIN/QR, expiry, used-at), `delivery_proofs` (photos, optional GPS), `delivery_incidents`, `delivery_disputes`, `delivery_audit`, `pricing_rules` (commission %, fixed, min/max, per seller or business), `order_allocations` (snapshot) and an append-only `allocation_ledger` with reversal rows.
- A delivery administrator account type that is not one of the four staff roles (`delivery_admins`).
- Screens: driver app area, company manager dashboard, delivery admin area, buyer tracking, seller price calculator.
- Functions only (no direct table writes), row-level security on every table, and tests for each item in your list.

## 4. Pricing rules I will build (amounts are settings, never typed into code)
Customer price = seller net + YOUcart commission + delivery allocation (+ any subsidy shown separately).
Your example (K100, K10, K30, K140) will be a test case only. Collection orders carry no delivery allocation. Free delivery is a label on a price that already contains the allocation, or a subsidy line that records who pays it (seller, YOUcart, or built into the price). A promotion can never reduce the delivery company's agreed share. The server calculates everything, and the client's numbers are ignored.

## 5. Security and privacy
- Drivers see only the pickup and drop details of jobs assigned to them, and only while the job is open. No buyer phone number beyond what the delivery needs (I propose a masked contact through the app).
- Companies are isolated from each other by row-level security and tested with two companies.
- Identity documents in a private bucket, opened only by short-lived links for the company manager and audited. YOUcart delivery admins get access only when handling an approval or dispute.
- Verification attempts are rate limited and logged, tokens are single use and expire. GPS is optional, only during an active job, and deleted by the existing purge.
- This adds new personal data (drivers' IDs, licences, vehicle plates, locations). It needs updates to the privacy notice, a retention rule and a lawyer's review before launch.

## 6. Payment provider dependencies (I do not know these answers)
I do not know whether MTN, Airtel or any Zambian aggregator can split one payment three ways. Please ask your provider in writing. Until they confirm, the plan is: record allocations only; no money moves through YOUcart. If splitting is unsupported, a reconciliation and settlement process is built but kept off until your lawyer and provider approve it.

## 7. Legal and operational dependencies
Whether delivery companies need a licence or insurance, how drivers are treated in law (contractors or employees), liability for damaged goods, how the delivery allocation is taxed, driver data under the Data Protection Act, and whether YOUcart collecting delivery money triggers payment-service rules (Bank of Zambia). Each needs a Zambian lawyer or accountant.

## 8. Milestones (each its own branch, pull request, tests, switch off)
1. Delivery switches, companies, managers, delivery admin, audit log, row-level security, isolation tests.
2. Driver registration, documents, approval, suspension, reactivation.
3. Pricing engine, rate cards, allocations snapshot, append-only ledger, seller and business price preview. Tests for every pricing case.
4. Delivery jobs: create, assign, accept or reject, reassign, status history, driver and buyer notifications.
5. Secure PIN and QR for collection and delivery, expiry, single use, failed attempt log, proof photos.
6. Failures, incidents, disputes, refund reversals, settlement eligibility, duplicate-settlement guard.
7. Screens: driver, company dashboard, admin, buyer tracking, seller view.
8. Staging project end-to-end run, phone testing, security register entries, production-readiness statement.

## 9. What I cannot do from here
Real-device testing and screenshots need your phone, and the staging run needs your TEST project (the GitHub workflow applies migrations there after merge). I will say clearly what was tested by automatic tests only. A feature is not called production-ready until it passed on TEST with real phones.

## 10. Decisions I need from you (I will use the defaults if you say nothing)
1. Who appoints delivery companies at first: you (delivery admin) only. *Default: yes.*
2. Does the delivery company or the seller choose the delivery rate? *Default: YOUcart delivery admin sets zone and vehicle rates; sellers cannot change them.*
3. Driver contact for buyers: masked in-app contact only. *Default: yes.*
4. Collection and delivery proof: 6-digit PIN plus QR, both single use. *Default: yes.*

## Progress log
- Milestone 1 (migration 0099, test `delivery_department.sql`): switches (off), delivery administrator, companies with approval, manager isolation, append-only audit log. Tested by automatic tests only; not yet run on TEST with phones.
- Milestone 2 (migration 0100, test `delivery_drivers.sql`): driver registration with identity, licence, plate, emergency contact and documents (private bucket), approval/reject/suspend/reactivate by the company manager (delivery admin may suspend only), every look at private details audited, areas and vehicle types per company. Automatic tests only so far.
- Milestone 3 (migration 0101, test `delivery_pricing.sql`): pricing engine. Zones and rates set by the delivery administrator; commission percent, fixed amount, minimum and maximum, seller and business arrangements set by a technical admin; delivery modes (buyer pays, free delivery in one price, seller-sponsored, YOUcart-sponsored). When a seller confirms an order whose listing uses the engine, the server sets the delivery fee (the typed fee is ignored) and writes a frozen allocation record. Old listings and orders behave as before. Limits I know about: delivery rates are by destination zone and vehicle only (not distance); commission is per item; the minimum order is checked when the seller confirms, not when the buyer orders.
- Milestone 4 (migration 0102, test `delivery_jobs.sql`): delivery jobs are created when the seller confirms an engine-priced delivery order; companies in the area are told, one company claims it, the manager assigns an approved driver with a big enough vehicle who works that area, the driver accepts or rejects (or auto-accepts by setting), reassign and cancel with reasons, buyer and seller tracking, per-job history that cannot be edited. Drivers see the street address and buyer first name only after accepting; no phone numbers are shown (masked contact is NOT built yet; drivers and buyers cannot call each other through the app). Collection, hand-over and delivery steps come in milestone 5.

### Milestone 5: secure collection and delivery checks (migration 0103)
- Seller shows a collection code, buyer shows a delivery code. Each is a 6-digit PIN plus a QR token from a secure random source, valid 30 minutes (setting), single use, stored only as salted hashes. A new code replaces the old one.
- Five wrong tries lock the code and tell the seller or buyer and the company manager. Every try is written to an append-only log.
- Only the assigned driver can verify. Only these functions move a job to collected, in transit or delivered. Delivery needs a proof photo first, and the proof photos live in a private bucket with job-scoped access.
- GPS on photos is thrown away unless the owner turns on `delivery.proof.gps_allowed` (off; privacy notice must be updated first).
- Delivery marks the order handed over; the buyer still confirms receipt as before.
- Tested automatically only (supabase/tests/delivery_verification.sql). Not tested with phones or on the TEST project yet. Camera upload and QR scanning screens come in milestone 7.

### Milestone 6: failures, incidents, ledger, settlements (migration 0104)
- Driver can report a failed attempt (buyer unavailable, seller unavailable, wrong address, damaged, refused, other). Before collection the job goes back to the company. After collection the driver retries up to `delivery.attempts.max` (2), then the job is marked failed. Damage needs a photo. A manager or the delivery admin can send a failed job out again as a new job.
- Buyer or seller can report a problem (not received, damaged, wrong address, other) within `delivery.dispute_window_hours` (48) of delivery. The company manager and delivery admin are told. Only the delivery admin can take earnings back (reversal).
- `allocation_ledger` is the permanent record: seller share, commission, company pay (and a YOUcart subsidy line when YOUcart funds free delivery) are posted automatically when a job is delivered, with the rate snapshot. Rows can never be edited or deleted. A refund is a new negative row pointing at the old one, and each row can be reversed once.
- Settlement: only rows past the problem window, with no open report, not reversed and in no settlement are ready. A row can be in only one settlement. A refund of money already paid is taken off the next settlement. Marking a settlement paid only records a reference; no money moves. Needs `delivery.settlement.enabled` (OFF).
- Not built: a ledger for collection orders (no delivery company involved), real provider fees (`provider_fee` kind exists but nothing writes it), a refund of the buyer's money (YOUcart does not hold funds; the order dispute process is unchanged). Payment-provider split support is still unknown and must be asked of the provider in writing.
- Tested automatically only (supabase/tests/delivery_ledger.sql).

### Milestone 7: app screens (no new migration)
- Driver (`/driver`, `/driver/job/[id]`): apply with documents, go online/offline, see offers and jobs, accept or reject (reason needed), enter the seller's code to collect, start the trip, take the delivery photo, enter the buyer's code, report a failure. Street address and buyer first name show only after accepting; no phone numbers are shown.
- Company manager (`/delivery-company`): apply, company code for new drivers, overview (drivers, jobs, earnings, ready to be paid, owed), new jobs in the company's areas, job list with status/date/driver filters, assign or cancel, approve/reject/suspend drivers, open problems, payments.
- Delivery administrator (`/delivery-admin`): approve companies, open problems and disputes (reversal only here), create settlements and record them as paid, recent activity.
- Buyer and seller (order screen): delivery progress, show the collection or delivery code, report a problem and see the answer.
- Entry points are in Settings > App > Delivery work. The screens do nothing until the delivery switches are on.
- NOT built (honest list): QR code display and scanning (codes are typed as 6 digits; the QR token exists in the database but is not shown), push notification history screen for drivers (notifications use the existing notification centre), zone and rate editing screens for the delivery admin (rates are set through the database functions), seller price preview screen, masked buyer-driver calling, map/GPS tracking for company drivers. Screens were checked by type-check and logic tests only; they have NOT been run on a phone or in a browser yet.

## M9: access by appointment (migration 0105)
- Delivery companies can no longer be applied for. The delivery administrator (two-step sign-in) creates a company and names its manager (`delivery_company_create`); more managers are added or removed by the administrator.
- Company managers need two-step sign-in for every manager action (`is_delivery_manager` checks `aal2`).
- Drivers join by invitation only: a manager invites a person (`delivery_driver_invite`); the person gives their details and documents; the manager approves. A database trigger on the drivers table enforces the invitation, so nothing can add a driver around it.
- `delivery_my_access()` tells the app which screens to show (menu hint only). Delivery administration lives in Staff tools; company and driver work sit in the selling and business area, visible only to appointed or invited people. The "Delivery work" buttons in Settings were removed.
- Technical admins appoint and remove delivery administrators on a new Staff tools screen (Delivery administrators).
- Not required: two-step sign-in for drivers (field phones). Decision for the owner if wanted.
