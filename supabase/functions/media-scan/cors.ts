// Which websites may call this function from a browser. Phones and the server are not affected by CORS.
// Extra sites can be added with the ALLOWED_ORIGINS secret (comma separated). Keep this file identical in
// verification-document-url (each function folder is deployed on its own).
export const DEFAULT_ORIGINS = [
  'https://youcart-mobile.vercel.app',
  'https://youcart-test.vercel.app',
  'http://localhost:8081',
  'http://localhost:19006',
];

export function corsHeaders(origin: string | null, extra: string | undefined): Record<string, string> {
  const allowed = [...DEFAULT_ORIGINS, ...(extra ?? '').split(',').map((s) => s.trim()).filter(Boolean)];
  const base = {
    'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
    Vary: 'Origin',
  };
  return origin && allowed.includes(origin) ? { ...base, 'Access-Control-Allow-Origin': origin } : base;
}
