# Money and delivery switches

Everything that earns money or moves a delivery is built, tested and **switched off**. Nothing is charged and nothing is tracked until you turn a switch on.
Turn switches on in the app: Staff tools, then "Money and delivery switches" (only the tech admin sees it). Every change needs a reason and is written to the audit log.

## The switches, and what you must decide before turning each on

| Switch | What it does | You must first |
|---|---|---|
| Payments | Mobile money payment in the app (code from earlier work, migration 0013) | Get an MTN MoMo and/or Airtel Money business account and their technical details. Get legal advice. |
| Live delivery tracking | Buyer sees the rider's last location, with an "Open in Maps" button | Know who sends the locations (see "Delivery" below) |
| Delivery partner | Seller asks for a partner delivery; the partner's server reports progress | Talk to your friend: how they report status, their fees, how they get paid |
| Seller commission | Records a commission owed by the seller when an order completes | Decide the percentage (you plan 3 to 5) and how you collect it |
| Buyer service fee | Adds a service fee to what the buyer pays | Decide the amount, and ask an accountant how it must be described and taxed |
| Paid promotion | Promoted row on the home page (hand-approved, from migration 0040) | Decide the price |
| Advertising campaigns | Sellers and businesses ask you to advertise for them | Decide a price list and who does the work |
| Sign in with phone number (SMS code) | "Use my phone number" option on the sign-in screen | Set up an SMS company in Supabase, accept a price per SMS, keep CAPTCHA and rate limits on (see below) |
| Seller plans (my suggestion) | Monthly plan with perks | Decide plan names, prices and what each includes |

## How each income stream works

1. **Commission.** Percentage of the **item price** only (not delivery). Placeholder is 4%. It is fixed on the order when the seller confirms, so changing the percentage later never changes an agreed order. It is written to the ledger when the order is completed.
2. **Ads.** Two kinds. (a) Promoted listings appear in the Promoted row on the home page. (b) Campaigns: a seller or business describes what to advertise, staff reply with a price, the seller accepts, staff start it after being paid.
3. **Buyer service fee (your "tax").** Placeholder is 2% of the item price, between K0 and K50. Shown to the buyer as a separate line before they agree. Fixed when the seller confirms. I called it a service fee, not a tax: whether it is legally a fee or a tax is for an accountant or lawyer in Zambia to say. I am not able to confirm that.
4. **Suggested fourth stream: seller plans.** A monthly plan (for example Business Plus) with perks. The perks are only text for now; nothing else in the app changes for a subscriber until you decide what each perk really does. Other ideas I did not build: a share of the delivery fee, a "featured shop" banner, paid extra photo slots.

## What is recorded, and what is not

Every amount owed or paid goes into one **ledger** (staff see it in "Campaigns, plans and fees"). The ledger **records**; it does not move money. Until mobile money is connected, staff type the payment reference (for example the MTN or Airtel transaction code) when they mark something collected. Staff cannot settle their own entries.

## Delivery

* Today: delivery by the seller's own rider with a 4 digit PIN (migration 0039). This keeps working.
* Live tracking: the database and the buyer screen are ready. The **sender** is not: the phone app does not yet send GPS points, because that needs a location library and a rider screen, and the right design depends on your partner. Options: the partner's server sends points to `delivery_track_push_partner`, or we add a rider mode in this app later.
* Partner delivery: `delivery_partner_request` (seller) and `delivery_partner_update` / `delivery_partner_eta` / `delivery_track_push_partner` (the partner's server, using the service key). These are a neutral shape. I do not know your friend's real system, so adapt it once you know.
* The buyer's PIN is still the proof of delivery, including for partners.
* Location points are only readable through `delivery_track_view` and are deleted by `delivery_locations_purge` (call it daily; keeps 7 days).
* The map is an "Open in Maps" link to the phone's own maps app. A map inside the app would need a maps key and more setup.

## Before you switch anything on (checklist)

1. Run migrations 0042, 0043 and 0044 on Supabase (after 0038 to 0041 if not yet done).
2. Mobile money: no provider code exists yet. Do not switch Payments on until it is connected and tested with small real amounts.
3. Decide the numbers in "Prices and percentages" on the switches screen.
4. Ask an accountant or lawyer about commission, the buyer fee, and any VAT or turnover tax on your income. I am not a lawyer or accountant and could be wrong about Zambian rules.
5. Update your terms and privacy text to describe fees and location sharing before turning them on.
6. Test each switch on a test account first.

## Not tested

All of this was tested in the database and with unit tests. It has not been run on a real phone, with a real rider, or with real mobile money.

## Phone sign-in (SMS code) setup

The app side is built and hidden. To use it: (1) in Supabase go to Authentication, then Sign In / Providers, then Phone, and connect an SMS company (Supabase supports Twilio, MessageBird, Vonage and Textlocal); (2) turn on CAPTCHA and keep the rate limits; (3) test with Supabase "test phone numbers" first, which send no real SMS; (4) only then turn the switch on. Twilio's published price for an SMS to Zambia was about $0.39 per message when I checked, which is high: get quotes first, and verify prices yourself because they change. Email sign-in stays free and always works.

## Seller fees owed, the unpaid-fees limit and one-off charges (migration 0068)

Buyers pay sellers directly, so YOUcart never sees the money. Fees are written to the ledger and the seller pays YOUcart by hand.

- **My fees** (seller, from Selling and business): what is owed and paid, month by month, and how to pay.
- **How sellers pay you** (tech admin, Staff tools, Money and delivery switches): the plain words sellers see on My fees.
- **Limits** (tech admin, same screen, both start at 0 = off):
  - Unpaid fees limit in kwacha. At or above it, the seller cannot publish new listings.
  - Days a fee may stay unpaid. Past it, the seller cannot publish new listings.
  - Live listings stay live. Drafts, edits and pausing still work. Paying (finance marks it collected) lifts the block at once.
  - The seller sees a warning on My fees when they are close.
- **One-off charges** (finance, Staff tools, Campaigns, plans and fees): a verification fee or shop page fee added by the seller's USR or SLR number. It is audited and joins the seller's list. Nothing charges these automatically yet; staff add them by hand.
- Not decided here: the limit, the days, the prices, and how fees must be described and taxed (owner and accountant).
- Known gap: a seller and buyer can agree a sale in chat and never complete it in YOUcart, so no commission is recorded. Fees that do not depend on seeing the sale (promotion, campaigns, plans, verification, shop page) are safer to start with.

## Commission for sales agreed in chat (migration 0069)

Most early sales will be agreed in chat and paid directly, outside a YOUcart order. So:

1. A buyer writes to the seller about a listing.
2. The seller marks the listing **Sold**.
3. YOUcart records the commission (the commission percent of the price when marked sold) and sends the seller a message that cannot be turned off: "You owe K__ commission. Please pay within N days to keep posting new listings." It opens **My fees**.
4. If it stays unpaid for N days, the seller cannot publish new listings until finance marks it collected. Live listings stay live.

- Needs **Seller commission** ON, and "Days a fee may stay unpaid" set to 3 (same screen). With days at 0 the message says "Open My fees to see how to pay" and nobody is blocked.
- One charge per listing, ever. No chat from a buyer, no charge. Sales made through a YOUcart order are skipped here (their commission is recorded by the order).
- Known gap: only the seller knows a sale happened. A seller who pauses or removes the listing instead of marking it sold is not charged. Rules that keep sellers honest (for example, reviews or "sold" badges that buyers value) are worth a thought.

## Provinces: opening YOUcart region by region (migration 0095)

Each of the ten provinces has its own on/off switch on the same screen (Staff tools, Money and delivery switches, section "Provinces"). **Lusaka is on. The other nine are off.**

- **Off:** its towns are hidden from every place picker (posting a listing, home town, addresses, verification forms, the home filter), and the database refuses a new listing, address, home town or branch there with the message "YOUcart is not open in X province yet."
- **On:** the towns appear straight away (apps look again within about a minute) and people there can post.
- **Turning one off again:** what is already there stays visible and keeps its town name. Only new or changed places are refused.
- **Safety:** at least one province must stay on. Only the tech admin can change a switch, with a reason, and it is audited.
- **Towns:** the 40 towns added in 0093 are already in the database. Their map points are approximate and only filled in for larger towns, so check them before you open a province. A single town cannot be switched on alone: the switch is per province.
- Android: the app needs a new build to show the Provinces section, but the switches and the blocking work for everyone as soon as the database change is applied.
