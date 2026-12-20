// Runs the retention jobs and deletes expired verification document FILES from storage.
// UNTESTED against a real Supabase project: the database functions it calls are tested, this file has only been written.
//
// What it does, in order:
//   1. public.run_retention_jobs()  -> purges browsing history, old notifications, crash reports, rate-limit rows and clears
//      identity numbers typed into old rejected applications.
//   2. public.verification_documents_due() -> for each expired document, removes the stored file, then marks it deleted.
//      A file that cannot be removed is NOT marked deleted, so it is retried on the next run.
//
// Secrets on the Supabase project: WORKER_SECRET (you choose it). SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are provided.
// Deploy:  supabase functions deploy retention-worker --no-verify-jwt
// Call it daily with the header  x-worker-secret: <WORKER_SECRET>  (the GitHub workflow "Run retention jobs" does this).
import { createClient } from 'npm:@supabase/supabase-js@2';

import { secretMatches } from './secret.ts';

Deno.serve(async (req) => {
  const secret = Deno.env.get('WORKER_SECRET');
  if (!secret || !secretMatches(req.headers.get('x-worker-secret'), [secret])) {
    return new Response('Not allowed', { status: 401 });
  }
  const db = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
    auth: { persistSession: false },
  });

  const jobs = await db.rpc('run_retention_jobs');
  if (jobs.error) return new Response(`Retention jobs failed: ${jobs.error.message}`, { status: 500 });

  let removed = 0;
  let failed = 0;
  for (let round = 0; round < 20; round++) {
    const due = await db.rpc('verification_documents_due', { p_limit: 100 });
    if (due.error) return new Response(`Could not list documents: ${due.error.message}`, { status: 500 });
    const rows = (due.data ?? []) as { id: string; bucket: string; path: string }[];
    if (rows.length === 0) break;
    const done: string[] = [];
    for (const r of rows) {
      const res = await db.storage.from(r.bucket).remove([r.path]);
      // Removing a file that is already gone is fine; any other error leaves the row for the next run.
      if (res.error && !/not.?found/i.test(res.error.message)) failed++;
      else done.push(r.id);
    }
    if (done.length > 0) {
      const marked = await db.rpc('verification_mark_deleted', { p_ids: done });
      if (marked.error) return new Response(`Could not mark documents deleted: ${marked.error.message}`, { status: 500 });
      removed += done.length;
    }
    if (done.length === 0) break; // nothing progressed; stop rather than loop
  }
  return new Response(JSON.stringify({ jobs: jobs.data, files_removed: removed, files_failed: failed }), {
    headers: { 'content-type': 'application/json' },
  });
});
