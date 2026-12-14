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
