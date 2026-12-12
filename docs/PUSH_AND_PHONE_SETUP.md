# Phone setup (iPhone and Android) and push notifications

Written in plain steps. **Nothing here has been tested on a real phone by me.** The steps follow Expo's published process as I understand it; names of buttons and prices on the Apple, Google, Firebase and Expo sites change, so check anything marked (verify) before paying or pressing it.

You need a laptop or desktop for the one-time build commands (a phone cannot run them). You do not need a Mac for iPhone: Expo's cloud builds it.

## What is already in the project
- Android and iPhone app id: `com.youcart.app` (`mobile/app.json`).
- The Expo project id is set in `mobile/app.json` (`extra.eas.projectId`).
- `mobile/google-services.json` is for `com.youcart.app` and `app.json` now points to it (it used to be named `google-services (1).json` and was not connected).
- `eas build --profile preview` makes the **TEST** app (practice data). `eas build --profile production` makes the **LIVE** app. Both profiles now carry their own Supabase address (production did not before, so a live build would not have found the database).

## A. One-time accounts
1. Expo account: expo.dev. The project owner is `blessings_12`.
2. Android: a Google Play Developer account (one-time fee, about 25 US dollars, verify).
3. iPhone: an Apple Developer Program membership (yearly fee, about 99 US dollars, verify). Without it you cannot install on iPhones or push to TestFlight.

## B. Build the app (laptop)
1. Install Node.js (LTS). Open a terminal in the `mobile` folder.
2. `npm install`
3. `npx eas-cli login` (sign in as the Expo owner).
4. Android test app (APK you can send to testers by link): `npx eas-cli build --platform android --profile preview`. When it finishes, Expo shows a link and QR code. Open it on the Android phone and install (allow "install unknown apps" if asked).
5. iPhone test app: `npx eas-cli build --platform ios --profile preview`. Internal iPhone builds only install on phones whose ID you register (`npx eas-cli device:create` gives a link to open on each iPhone). Easier for many testers: build `--profile production` and send to **TestFlight** (step D).
6. Sign in with Apple when EAS asks, and let it create the certificates and the push key for you. Say yes.

## C. Android release
1. `npx eas-cli build --platform android --profile production` (makes an .aab file).
2. Play Console: create the app, then Testing, Internal testing, upload the .aab, add tester emails, share the opt-in link.
3. Before public release Google asks for the privacy policy link, Data safety form and screenshots (see `docs/STORE_CHECKLIST.md`). New personal developer accounts may have to run a closed test with real testers for a period before production (verify the current rule).

## D. iPhone release
1. `npx eas-cli build --platform ios --profile production`
2. `npx eas-cli submit --platform ios` (uploads to App Store Connect). You first create the app record in App Store Connect with bundle id `com.youcart.app`.
3. In App Store Connect, TestFlight: add testers by email. They install the TestFlight app and then YOUcart.
4. For the public App Store: privacy details, screenshots, a demo account for the reviewers.

## E. Turn push notifications on again
Push only works in a built app (steps B to D), never in Expo Go or the web page.

**One-time, Android (needed or Android push does nothing):**
1. In the Firebase console open the project that holds the `com.youcart.app` Android app.
2. Project settings, Service accounts, "Generate new private key" (downloads a .json). Keep it private. Never put it in GitHub.
3. On your laptop: `npx eas-cli credentials`, choose Android, then the push (FCM V1) option and upload that file. (Menu wording changes: verify against Expo's "Set up FCM V1 credentials" page.)
4. Build again (step B/C). `google-services.json` is already wired into the app.

**One-time, iPhone:** EAS creates the Apple push key during the first iOS build (B.6). If it was skipped, run `npx eas-cli credentials`, iOS, and let it create a push key.

**For each person, on the phone:**
1. Install the new build.
2. Sign in. Open Account, Notification settings.
3. Press "Turn on push for this phone". Allow when the phone asks.
4. If you pressed "Don't allow" before, the app cannot ask again. iPhone: Settings, YOUcart, Notifications, Allow Notifications. Android: Settings, Apps, YOUcart, Notifications, on.
5. Leave "Push to this phone" on for the kinds of alerts you want.
6. Note: signing out turns push off for that phone on purpose, so the next person does not get your alerts. Sign in and press the button again.

**Server side:** the `send-notifications` function must be deployed and scheduled (see `docs/SCHEDULED_JOBS.md`). Without it, alerts appear inside the app but are not pushed.

## F. If push still does not arrive
- The app says "not available in this version": the build is old or has no Expo project id.
- Check on TEST first with a TEST build and a made-up account.
- Expo has a push tool at expo.dev/notifications where you can paste a phone's token and send a test (verify it is still there).

## G. iPhone without an Apple account: the web app with push alerts
Works on iPhones with iOS 16.4 or newer (I am not certain of every detail on every iPhone; test on a real one).
1. On the iPhone, open the site in **Safari** (TEST: youcart-test.vercel.app, LIVE: youcart-mobile.vercel.app). Other browsers cannot add it to the Home Screen the right way.
2. Tap **Share**, then **Add to Home Screen**, then **Add**.
3. Open YOUcart **from the new icon** (not from Safari). Sign in.
4. Account, Notification settings, **Turn on push for this phone**, allow when asked.
How it works: the app registers the browser with `public/sw.js` and stores the subscription as a push token with platform `web` (migration 0078). The `send-notifications` function sends web alerts with the VAPID keys. The public key is `EXPO_PUBLIC_VAPID_PUBLIC_KEY` (Vercel and `eas.json`); the private key is the Supabase secret `VAPID_PRIVATE_KEY` (and `VAPID_PUBLIC_KEY` with the same public value). TEST and LIVE use different key pairs. Never put the private key in GitHub.
Alerts still need the `send-notifications` function to be scheduled (see `docs/SCHEDULED_JOBS.md`).

## H. iPhone TestFlight (needs a paid Apple Developer account)
1. Join the Apple Developer Program at developer.apple.com (yearly fee, verify the price).
2. In App Store Connect create the app with bundle id `com.youcart.app`.
3. Build in Expo's cloud: `eas build --platform ios --profile production` (or ask Claude to start it from the Expo connection). Say yes when EAS offers to create certificates and the **push key**; this is what makes iPhone push work in the real app.
4. Submit to TestFlight with `eas submit --platform ios`, add testers by email.
