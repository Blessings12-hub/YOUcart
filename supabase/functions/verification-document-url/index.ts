// Opens one verification document for a support officer.
//
// 1. The caller's own JWT is forwarded, so the database sees the real officer (and their two-factor level).
// 2. public.verification_open_document() checks support role + aal2 + not-own-application + scan clean, writes the
//    audit row FIRST, and returns the bucket, path and lifetime.
// 3. Only then is a signed link created with the service role. It lasts a minute (platform setting).
//
// Safety scan: verification documents start as scan_status = 'pending' and nothing else ever moves them on, so before
// this fix every document was refused ("has not passed the safety scan") and the app showed only "Edge Function
// returned a non-2xx status code". Now, when (and only when) the database has already confirmed the caller is allowed to
// open the file and the only thing standing in the way is the pending scan, this function checks the file itself:
// the real type must match what was registered (JPG, PNG or PDF) and a PDF may not carry scripts or embedded files.
// The verdict is computed here from the stored bytes; the caller supplies only the document id. The result is recorded
// through public.verification_record_scan() (service role only), then the open is retried.
// This is not a full antivirus engine; it catches disguised files and active PDF content, and only reads the first 1 MB.
//
// Deploy:  supabase functions deploy verification-document-url      (production AND preview/test projects)
// Secrets: SUPABASE_URL, SUPABASE_ANON_KEY and SUPABASE_SERVICE_ROLE_KEY are provided by Supabase.
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';

import { corsHeaders } from './cors.ts';

const makeJson = (cors: Record<string, string>) => (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });

// Bytes to text one byte per character. Done in small pieces: spreading a 1 MB array into String.fromCharCode in one
// go throws "Maximum call stack size exceeded", which would have made every PDF fail.
const ascii = (b: Uint8Array, from: number, to: number) => {
  let out = '';
  for (let i = from; i < to; i += 8192) out += String.fromCharCode(...b.subarray(i, Math.min(i + 8192, to)));
  return out;
};

// Returns 'clean' or a short reason the file is refused.
function verdict(mime: string, head: Uint8Array): 'clean' | string {
  if (head.length < 12) return 'file is empty or too short';
  switch (mime) {
    case 'image/jpeg':
      return head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff ? 'clean' : 'not a real JPEG';
    case 'image/png':
      return head[0] === 0x89 && ascii(head, 1, 4) === 'PNG' ? 'clean' : 'not a real PNG';
    case 'application/pdf': {
      if (ascii(head, 0, 5) !== '%PDF-') return 'not a real PDF';
      const text = ascii(head, 0, head.length);
      return /\/(JavaScript|JS|Launch|OpenAction|EmbeddedFile)\b/.test(text) ? 'PDF contains scripts or embedded files' : 'clean';
    }
    default:
      return 'unsupported type';
  }
}

type Admin = ReturnType<typeof createClient>;

// Reads the start of the stored file, decides, records. Returns 'clean' | 'infected' | 'failed'.
async function scanDocument(admin: Admin, documentId: string): Promise<'clean' | 'infected' | 'failed'> {
  const { data: doc } = await admin
    .from('verification_documents')
    .select('storage_bucket, storage_path, mime_type, scan_status, deleted_at')
    .eq('id', documentId)
    .maybeSingle();
  if (!doc || doc.deleted_at) return 'failed';
  if (doc.scan_status === 'clean' || doc.scan_status === 'infected') return doc.scan_status; // never re-decided

  const signed = await admin.storage.from(doc.storage_bucket).createSignedUrl(doc.storage_path, 60);
  if (signed.error) {
    console.error('verification scan: could not sign', signed.error.message);
    return 'failed';
  }
  const res = await fetch(signed.data.signedUrl, { headers: { Range: 'bytes=0-1048575' }, signal: AbortSignal.timeout(15_000) });
  if (!res.ok && res.status !== 206) {
    console.error('verification scan: could not read file, status', res.status);
    await admin.rpc('verification_record_scan', { p_document: documentId, p_result: 'failed' });
    return 'failed';
  }
  const head = new Uint8Array((await res.arrayBuffer()).slice(0, 1048576));
  const reason = verdict(String(doc.mime_type), head);
  const result = reason === 'clean' ? 'clean' : 'infected';
  const { error } = await admin.rpc('verification_record_scan', { p_document: documentId, p_result: result });
  if (error) {
    console.error('verification scan: could not record', error.message);
    return 'failed';
  }
  if (result === 'infected') console.warn('verification scan: refused', documentId, reason);
  return result;
}

Deno.serve(async (req) => {
  // Worked out per request, so two callers at the same time can never share headers.
  const cors = corsHeaders(req.headers.get('Origin'), Deno.env.get('ALLOWED_ORIGINS'));
  const json = makeJson(cors);
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  if (req.method !== 'POST') return json({ error: 'Use POST.' }, 405);

  const auth = req.headers.get('Authorization');
  if (!auth) return json({ error: 'Sign in first.' }, 401);

  let documentId = '';
  try {
    documentId = String((await req.json()).document_id ?? '');
  } catch {
    return json({ error: 'Bad request.' }, 400);
  }
  if (!/^[0-9a-f-]{36}$/i.test(documentId)) return json({ error: 'Bad document.' }, 400);

  const url = Deno.env.get('SUPABASE_URL')!;
  const asUser = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false },
  });
  const admin = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });

  let { data, error } = await asUser.rpc('verification_open_document', { p_document: documentId });

  // The database checks the caller (support role, two-factor, not their own application) BEFORE it checks the scan, so
  // reaching this message means the caller is allowed and only the scan is missing.
  if (error && /safety scan/i.test(error.message)) {
    const outcome = await scanDocument(admin, documentId);
    if (outcome === 'clean') {
      ({ data, error } = await asUser.rpc('verification_open_document', { p_document: documentId }));
    } else if (outcome === 'infected') {
      return json({ error: 'This file failed the safety check and cannot be opened.' }, 403);
    } else {
      return json({ error: 'The safety check could not run on this file. Try again in a moment.' }, 503);
    }
  }

  if (error || !data || !data[0]) return json({ error: error?.message ?? 'Not allowed.' }, 403);

  const { bucket, path, seconds } = data[0] as { bucket: string; path: string; seconds: number };
  const signed = await admin.storage.from(bucket).createSignedUrl(path, Math.min(Math.max(seconds, 10), 120));
  if (signed.error) return json({ error: 'Could not open the file.' }, 500);
  return json({ url: signed.data.signedUrl, expires_in: seconds });
});
