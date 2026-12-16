# Launch checklist: Phase 1, technical verification

Checked against the code and the LIVE and TEST databases on 12 December 2026. "Verified in code" means I read the code or ran its tests; it does **not** mean it was tried on a phone. Nothing in this phase has been run on a real phone yet, so every box below starts unticked.

Rule: do the items in this order. Items 4 to 11 can all be tried **now**, on a phone browser, on the TEST website (https://youcart-test.vercel.app). You do not need a phone app build for them. Build the Android app (items 1 and 2) in parallel.

Status words: **Ready** = nothing to change, just test. **Blocked** = something outside the code must happen first. **Gap** = a real hole found.

| # | Item | Code status | Blocked by |
|---|---|---|---|
| 1 | Initialise EAS, set the project ID | Done in code: project ID set in `mobile/app.json` (12 Dec). Still confirm the owner matches your Expo username | You |
| 2 | Android preview APK | Ready: `preview` profile builds an `.apk`, package `com.youcart.app` matches `google-services.json` | Item 1 |
| 3 | iPhone preview app | Ready in config (`com.youcart.app`) | Item 1 and a paid Apple Developer account (verify the current fee) |
| 4 | Register, sign in, password recovery | Verified in code. Reset link fixed in PR #89 | Supabase redirect URLs (see 4) |
| 5 | Buyer shopping and browsing | Verified in code and database tests | none |
| 6 | Seller registration and verification | Verified in code (4 steps plus documents) | A staff account to approve |
| 7 | Business registration and verification | Verified in code (5 steps plus documents) | A staff account to approve |
| 8 | Messaging and notifications | Chat verified. In-app notifications verified. **Push is not working yet** | Firebase key, item 1, scheduling `send-notifications` |
| 9 | Orders, cancellations, disputes | Verified in code and database tests. Order timer is scheduled on LIVE | none |
| 10 | Account deletion | Verified: Delete account is in Settings, Security | Test it |
| 11 | Uploads and image storage | Storage buckets and rules exist in the migrations. Scanner function deployed | none |
| 12 | Airtel, MTN and weak connections | Slow-connection handling exists in code (retries, timeouts, saved last screens, data saver). **Never measured** | Real SIMs |

## Do this first: three things only you can do (all from a phone)

**A. Turn on branch protection for `main`** (I could not change it: GitHub refused my connection). At the moment anyone with write access can push straight to `main` and nothing forces the checks to pass.
1. GitHub, repo `YOUcart`, Settings, Branches (or Rules, Rulesets), Add rule for `main`.
2. Tick: require a pull request before merging; require status checks to pass and add these three: `Migrations and security tests`, `App typecheck and unit tests`, `Web build`; block force pushes; block deletions.
3. Leave "include administrators" **off** so you can still fix an emergency. Required approvals: 0 while you are the only person (GitHub does not let you approve your own pull request). Raise it to 1 when a second person joins.
4. Check: the change is saved when the rule appears in the list.

**B. Create the Expo project and send me the project ID** (item 1, below).

**C. Supabase Authentication, URL Configuration:** Site URL `https://youcart-mobile.vercel.app`; Redirect URLs `https://youcart-mobile.vercel.app/**` and `https://youcart-test.vercel.app/**`. Without this, the password-reset link and email links will not come back to the app. Do the same on the TEST project.

## 1. Initialise EAS and set the project ID

Why it matters: `eas build` and push tokens need a project ID. Today `extra.eas.projectId` is `""` in `mobile/app.json`.

1. Make a free account at expo.dev. The username must be `blessings_12`, because `app.json` says `"owner": "blessings_12"`. If your username is different, tell me and I will change that line.
2. On expo.dev, create a new project named `YOUcart` with slug `YOUcart`. Open it and copy the **project ID** (a long code like `xxxxxxxx-xxxx-...`). It is not a secret. (I am not certain of the exact buttons on expo.dev today; if you cannot find it, tell me what you see.)
3. Send me the ID in chat. I put it in `mobile/app.json` and open a pull request.
4. Alternative if you have a computer or GitHub Codespaces (a terminal in the browser): in `mobile/` run `npx eas-cli login` then `npx eas-cli init`, which fills it in for you.
5. Pass: `mobile/app.json` shows a real ID and `npx eas-cli project:info` names the project.

## 2. Build the Android preview app

This builds the **TEST** app (practice data, red TEST strip).
1. First build needs a terminal, because Expo creates your Android signing key and asks you to confirm. Use a computer, or GitHub Codespaces: open the repo, Code, Codespaces, Create. Then: `cd mobile`, `npx eas-cli login`, `npx eas-cli build --platform android --profile preview`.
2. Expo shows a link and QR code when it finishes (usually 10 to 30 minutes on the free plan queue; verify). Open the link on the Android phone, allow "install unknown apps", install.
3. After the first build the key exists. Later I can add a GitHub button ("Run workflow") that builds for you without a terminal. That needs one secret, `EXPO_TOKEN`, created at expo.dev, Account settings, Access tokens, and pasted into GitHub, Settings, Secrets and variables, Actions. Tell me when you want it.
4. Pass: the app installs, opens, shows the TEST strip, and you can sign in with a TEST account.

## 3. iPhone preview app

Needs a paid Apple Developer account and each test phone registered (`docs/PUSH_AND_PHONE_SETUP.md`, section B). Until then, iPhone users can use the website: open the site in Safari, Share, Add to Home Screen. Treat the iPhone app as a later phase unless many of your first users have iPhones.

## 4. Registration, login, password recovery (TEST site)

1. Sign up with a new email. The email arrives (check spam). Tap the link: you land signed in.
2. Sign up with a phone number. The "verify you are human" check passes and the SMS code arrives. Note the minutes it took.
3. Sign out. Sign in. Wrong password shows a clear message.
4. Forgot password: request it, open the email on the same phone, tap the link. You should see **Choose a new password**. Set one, then sign in with it.
5. Known risks: the SMS provider (Ontech) had stuck messages on LIVE; email on LIVE uses Supabase's built-in sender, which has low hourly limits (verify on the current Supabase pages). Your Gmail sender is not switched on, so do not promise email notifications.
6. Pass: all five steps work on two different phones.

## 5. Buyer shopping and browsing

Follow `docs/PHONE_TEST_CHECKLIST.md`, section 4, plus: search, filters (category, area, price), the "Anywhere" and "All" chips, saving a listing, the Home page (at most three shelves), comparing two listings, cart and checkout up to the order screen. Pass: no blank screens, no wrong prices, back button always works.

## 6 and 7. Seller and business registration and verification

1. Apply as a seller: go through every step; leave a starred question empty and confirm **Next is blocked and says what is missing**; upload an ID photo; send. You should see "You're all set".
2. Repeat as a business.
3. On TEST, sign in as a staff account (add yourself in `admin_roles`, see README, First admin; two-factor is required), open the application, approve it. The applicant gets a notification and the selling tools appear.
4. Also reject one with a reason and confirm the applicant sees the reason.
5. Pass: approval and rejection both reach the applicant, and the document can be opened by staff only (each opening is written to the audit log).

## 8. Messaging and notifications

Two phones, buyer and seller.
1. Message, reply, and watch for: typing under the name, Online or Last seen, one tick then two ticks then blue ticks, the time on each message, reply to a message, react with an emoji, delete for me, delete for everyone, report. Chat privacy switch: Notification settings, Privacy and offers.
2. In-app notifications: order events, messages and verification results appear under the bell.
3. **Push does not work yet.** To switch it on: (a) item 1, (b) create a Firebase project, put its Android key into Expo (see `docs/PUSH_AND_PHONE_SETUP.md`), (c) schedule the `send-notifications` function (see below), (d) rebuild the app. I have not been able to test push on a real phone.
4. Pass: everything in step 1 works with two people, and in-app notifications arrive.

## 9. Orders, cancellations and disputes

Place an order as a buyer; seller confirms, rejects, or lets it time out; buyer cancels; hand-over and completion; open a dispute with evidence; staff settle it. Check receipts and the order history on each screen. The timer that expires unanswered orders is scheduled on LIVE (every 10 minutes). Pass: every state is reachable and no order gets stuck.

## 10. Account deletion

Settings, Security, Delete account. Test on a throwaway TEST account that has a listing and a chat. Confirm: you are signed out, you cannot sign in again, your listings disappear. Know what the app keeps by law and for how long (`docs/LEGAL_DATA_MAPPING.md`, retention in `docs/SCHEDULED_JOBS.md`). The stores also want a public web page where someone can ask for deletion without installing the app (`docs/STORE_CHECKLIST.md`); that page does not exist yet.

## 11. Uploads and image storage

On a real phone: add a listing with 5 photos taken by the phone camera (large files), over mobile data. Confirm photos show on the listing, in the seller's list and to another person. Upload a seller document. Try a photo that is too big and a wrong file type: the message should be clear. Watch the photo-scan result (the `media-scan` function is deployed on both projects). Pass: no lost photos, no endless spinner.

## 12. Airtel, MTN and weak internet

1. Use one Airtel and one MTN SIM, in a place with weak signal. Also turn on the phone's Data Saver and try Aeroplane mode mid-action.
2. Do: open Home, open a listing, send a chat message, post a listing, place an order. Write down: seconds to first screen, any error text, anything lost.
3. The app is built to retry, time out cleanly, and show the last saved screen when offline (`mobile/src/lib/resilientFetch.ts`, `snapshot.ts`, `dataSaver.ts`), but none of this has been measured on a real network.
4. Pass: no data lost, clear messages, a message you sent while offline is not duplicated.

## Timers that are NOT running on LIVE (checked in the LIVE database today)

Scheduled and working: order maintenance (every 10 minutes), browsing history purge, daily retention jobs.
Not scheduled: **`send-notifications`** (push and email delivery), `close_resolved_tickets()` (support tickets stay "resolved" instead of closing), `staff_vote_tick()` (staff votes will not open or close by themselves). Old-notification clean-up is part of the daily retention job, which is scheduled. The payments timer is not needed while payments are off. Details and SQL: `docs/SCHEDULED_JOBS.md`. Tell me and I will schedule the safe database ones on LIVE. On LIVE, `run_staff_birthdays()` is scheduled every 15 minutes (job `youcart-birthdays`, plus `youcart-birthday-logs` daily) since 2026-12-16.

## What the other phases contain

Your tracker showed 39 items; only Phase 1 (12 items) was in the message I received. Send me the other 27 and I will check them against the code the same way.
