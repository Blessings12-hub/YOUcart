# Reliability notes: load test, backups and recovery

## Load test (done on the TEST database, rolled back afterwards)
I added 100,000 live listings to a copy of the data and timed the main search calls.

| Search | Before migration 0086 | After |
|---|---|---|
| First page, newest | about 3,600 ms | about 150 ms (first call), a few ms after |
| First page, price low to high / high to low | about 1,100 ms | 2-3 ms |
| Category and place filter | about 1,000 ms | 1 ms |
| Page 250 (deep paging) | 150 ms | 87 ms |
| Word search ("phone item 77") | about 1,300 ms | about 1,050 ms |

Word search is the one still slow at 100,000 listings. It is fine for launch (you have 0 listings). Revisit when the catalogue passes about 20,000 listings: the fix is to search title and description with one combined text index.

Not tested: many people using the app at the same moment (needs a separate load-testing tool and a throw-away project, so it does not disturb real data).

## Error monitoring
The app already reports its own crashes to the database (table `client_errors`). Technical admins see them under Staff tools, App health. The new global error handler (PR #115) also records errors on the phone itself, shown in Account, Safety tips, Speed report.

## Backups and recovery (please check these yourself)
I am not certain of the details of your Supabase plan. Please open the Supabase dashboard for the LIVE project, then Database, then Backups, and check:
1. Are daily backups listed? My understanding is that daily backups come with paid plans and the free plan has none. Please verify on Supabase's pricing page.
2. If you want to restore to any minute, that is a paid add-on called point-in-time recovery (again, please verify).
3. If there are no backups, upgrade before launch, or export the data yourself on a schedule.

Recovery plan if data is lost or damaged:
1. Stop changes: switch the app to read-only by turning off posting (Staff tools, Money and delivery switches).
2. Restore the newest backup in the Supabase dashboard (Database, Backups, Restore). This replaces current data with the backup, so anything newer is lost.
3. Re-check: sign in, open a listing, send a chat message, place a test order on the TEST site first.
4. Tell users what was lost (orders and messages since the backup).
5. Practise this once on the TEST project before launch so the first time is not during a real problem.

## Watching for password guessing (failed sign-ins)

The database does not record failed sign-ins, but the Supabase logs do. In the Supabase dashboard open Logs, then run this
(or ask Claude to run it through the logs tool). It lists sign-in calls from the last 24 hours by outcome. Many `400` results
on `/auth/v1/token` in a short time mean someone is guessing passwords.

```sql
select log_attributes['request.path'] p, log_attributes['response.status_code'] s, count(*) c
from logs where source = 'edge_logs' and log_attributes['request.path'] like '/auth/v1/%'
group by p, s order by c desc
```

Checked 15 December 2026: in the previous 24 hours there were 3 successful sign-ins and no failed ones.
Turn on the sign-in attempt limits and leaked-password protection under Authentication in the Supabase dashboard.

## Not done yet, and why

- **Many people at once, from real phones over the internet.** The test server cannot be reached from the place I work, so this part is not done. Use a load tool from your own network (for example k6) against the TEST site only, never the live one.

## Load test on a local copy (15 Dec 2026)

Done on a copy of the database on a small 2-CPU machine, so the numbers are only a rough guide. Real Supabase hardware, the network and the plan's connection limits are different. Not a test of the live service.

- **Races** (the repo's `concurrency.sh`, 10 items per scenario, 11 scenarios): two buyers for the last item, several confirms at once, double votes, repeated daily jobs. All passed.
  Running it at 30 rounds ran out of connections on the local server (limit 100). That was the test machine, not the app, but it shows the limit exists: Supabase's own connection limit depends on the plan, so check it before a big launch.
- **Search with 50,000 active listings**, 2 CPUs, no errors in any run:
  - 1 person at a time: about 39 ms per search.
  - 10 at once: about 91 ms each, about 110 searches a second.
  - 40 at once: about 1.1 s each, about 36 searches a second. Searches queue up when all CPUs are busy.
- Reading: the database is fine for a few hundred people a day at launch. If many hundreds search in the same second, use a bigger Supabase compute size. I am not certain how it would behave on your plan, so test on TEST first.

## Android updates without a new install (expo-updates, added 15 Dec 2026)

- The app now checks for updates when it opens. A downloaded update is used the NEXT time the app opens. If an update fails to start, the app falls back to the version inside the install.
- **This needs one new Android build first.** Builds made before this change cannot receive updates. After that build is installed, JavaScript and screen changes can be sent without a new APK.
- **What an update cannot change:** anything native (a new permission, a new library with native code, the app icon, notification set-up). Those still need a new build. The update is only sent to builds with the same native "fingerprint", so an update never reaches a build it could break.
- **How to send one:** in the Expo site, open the project, Workflows, and run "Send an update to the TEST Android app" (channel `preview`) or "...LIVE Android app" (channel `production`). Try TEST first.
- **Not tested on a real phone.** I could not install the app from here, and the Android crash on an older build is still not explained. Install the new build on TEST, open it twice, then send a small test update and confirm it arrives before relying on this.
- The website is not affected: it already updates on every merge.

## More load numbers (18 Dec 2026)
See `docs/LOAD_TEST_K6.md` for the new database timings (new accounts, notifications, opening a listing) and for the k6 test you can run on the TEST site from GitHub.
