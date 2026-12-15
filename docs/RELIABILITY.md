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

- **Many people at once.** Search speed was tested with 100,000 listings, one request at a time. Testing many phones at the same time needs a load tool run from outside; it has not been done.
- **Over-the-air Android updates (expo-updates).** Every Android fix needs a new APK today. Adding updates changes the app's startup, so it should wait until the Android "keeps stopping" crash is understood and fixed. Doing both at once would make the crash harder to trace.
