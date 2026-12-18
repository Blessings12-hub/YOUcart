# Load test on the TEST site (many people at once)

**Only ever against TEST.** The script refuses to run if the address is the LIVE project.

## Easiest way (no computer needed)
1. On GitHub, open the repo, then **Actions**, then **Load test the TEST site**, then **Run workflow**.
2. Leave "peak" at 100 the first time. Try 200 and 400 on later runs if it stays healthy.
3. Open the finished run and read the k6 summary at the bottom of the log. Look at:
   - `http_req_failed` (should be under 2%)
   - `http_req_duration{name:search_listings}` p(95) (target under 1.5 seconds)
   - `http_req_duration{name:open_listing}` p(95) (target under 1 second)
   - the green or red tick next to each threshold line.

The browse test does what a visitor does: open the app, load categories, search, open three listings and similar items.
It runs about 5.5 minutes, ramping up to the peak you chose.

## Caveats
- It runs from GitHub's servers, which are fast, so real phones on Zambian networks will feel slower than these numbers.
- TEST has very few listings. Search on a nearly empty database is faster than on a busy one, so add test data first (or treat the result as a best case). The local test with 50,000 listings is in `docs/RELIABILITY.md`.
- While it runs, watch Supabase Dashboard, then Reports, for CPU and connections on the TEST project.
- Check the Supabase plan limits for TEST and LIVE yourself (connections and requests per second). I do not know your plan's limits.

## Sign-in and photo-upload tests (optional, need test accounts)
1. Make 20 or more throw-away accounts on TEST. Give each a draft listing.
2. Copy `load/k6/users.example.json` to `load/k6/users.json` and fill in emails, passwords and the draft listing id for each.
   That file is ignored by git. Never commit real passwords.
3. Run from a computer with k6 installed:
   `k6 run -e SUPABASE_URL=https://dknmyaemcbrkhxvxcpgb.supabase.co -e ANON_KEY=<TEST publishable key> -e USERS_FILE=load/k6/users.json load/k6/youcart-test.js`
4. Sign-in answers 429 when the limit is hit. Those are counted as `refused_by_rate_limit`, not hidden.

## What has been measured and what has not
Measured on my own machine (a throw-away copy of the database, 2 CPU cores, no internet in the way). These are the database speeds only:

| Test | 1 person | 10 at once | 40 at once |
|---|---|---|---|
| Search (2,000 listings) | 2.7 ms | 14 ms each, about 700 per second | 57 ms each, about 700 per second |
| Open a listing | not run | 4.4 ms each, about 2,200 per second | 20 ms each, about 2,000 per second |
| Send a notification | 1.1 ms | 4.5 ms each, about 2,200 per second | 20 ms each, about 2,000 per second |
| 3,000 new accounts in one go | 0.18 seconds in total | | |

Earlier with 50,000 listings: search 39 ms, 91 ms and 1.1 seconds at 1, 10 and 40 at once.

Not measured: real internet traffic (the script above does that), your Supabase plan's limits, photo upload load, sending the push notifications themselves (the notification queue was measured, not the delivery through Expo), and a sign-in burst against real Supabase Auth.
