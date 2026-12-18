// YOUcart load test for the TEST project ONLY. Never point this at LIVE.
//
//   k6 run -e SUPABASE_URL=https://dknmyaemcbrkhxvxcpgb.supabase.co -e ANON_KEY=<TEST publishable key> load/k6/youcart-test.js
//
// Optional (needs test accounts you create on TEST, see docs/LOAD_TEST_K6.md):
//   -e USERS_FILE=load/k6/users.json   -> adds the sign-in and photo-upload scenarios
//   -e SCENARIOS=browse,signin,upload  -> choose what to run (default: browse, plus signin/upload when USERS_FILE is set)
//   -e PEAK=200                        -> most people at once for the browse scenario (default 100)
import http from 'k6/http';
import { check, sleep } from 'k6';
import { SharedArray } from 'k6/data';
import { Counter } from 'k6/metrics';

const BASE = (__ENV.SUPABASE_URL || '').replace(/\/$/, '');
const KEY = __ENV.ANON_KEY || '';
const LIVE_REF = 'dbjyvwmrlijibsxtzjuz';
if (!BASE || !KEY) throw new Error('Set SUPABASE_URL and ANON_KEY (the TEST project).');
if (BASE.includes(LIVE_REF)) throw new Error('That is the LIVE project. This test is for TEST only.');

const PEAK = Number(__ENV.PEAK || 100);
// Either a file of accounts, or LOADTEST_PASSWORD + LOADTEST_USERS to use loadtest1..N@example.com (throwaway TEST accounts).
const N_USERS = Number(__ENV.LOADTEST_USERS || 0);
const users = __ENV.USERS_FILE
  ? new SharedArray('users', () => JSON.parse(open(__ENV.USERS_FILE)))
  : N_USERS > 0 && __ENV.LOADTEST_PASSWORD
    ? Array.from({ length: N_USERS }, (_, i) => ({ email: `loadtest${i + 1}@example.com`, password: __ENV.LOADTEST_PASSWORD }))
    : [];
const wanted = (__ENV.SCENARIOS || ('browse' + (users.length ? ',signin,upload' : ''))).split(',');

const refused = new Counter('refused_by_rate_limit');
const H = { apikey: KEY, 'Content-Type': 'application/json' };
const TERMS = ['phone', 'laptop', 'sofa', 'shoes', 'bike', 'tv', 'fridge', 'dress', 'car', 'table'];
const pick = (a) => a[Math.floor(Math.random() * a.length)];
const rpc = (name, body, headers = H) => http.post(`${BASE}/rest/v1/rpc/${name}`, JSON.stringify(body), { headers, tags: { name } });

const all = {
  browse: { executor: 'ramping-vus', exec: 'browse', startVUs: 1, stages: [
    { duration: '1m', target: Math.round(PEAK / 4) }, { duration: '2m', target: PEAK }, { duration: '3m', target: PEAK }, { duration: '30s', target: 0 } ] },
  signin: { executor: 'ramping-arrival-rate', exec: 'signin', startRate: 1, timeUnit: '1s', preAllocatedVUs: 50, maxVUs: 300, stages: [
    { duration: '30s', target: 5 }, { duration: '1m', target: Number(__ENV.SIGNIN_RATE || 20) }, { duration: '30s', target: 0 } ] },
  upload: { executor: 'constant-vus', exec: 'upload', vus: Number(__ENV.UPLOAD_VUS || 10), duration: '2m' },
};
export const options = {
  scenarios: Object.fromEntries(Object.entries(all).filter(([k]) => wanted.includes(k))),
  thresholds: {
    http_req_failed: ['rate<0.02'],
    'http_req_duration{name:search_listings}': ['p(95)<1500'],
    'http_req_duration{name:open_listing}': ['p(95)<1000'],
    'http_req_duration{name:signin}': ['p(95)<2500'],
    'http_req_duration{name:upload_photo}': ['p(95)<5000'],
  },
};

// What a visitor does: open the app, search, open a few listings.
export function browse() {
  let r = rpc('open_provinces', {});
  check(r, { 'provinces ok': (x) => x.status === 200 });
  r = http.get(`${BASE}/rest/v1/categories?select=id,name,slug,parent_id&is_active=eq.true`, { headers: H, tags: { name: 'categories' } });
  check(r, { 'categories ok': (x) => x.status === 200 });
  sleep(1 + Math.random() * 2);

  r = rpc('search_listings', { p_term: pick(TERMS), p_category_id: null, p_location_id: null, p_conditions: null, p_min_price: null,
    p_max_price: null, p_verified_only: false, p_sort: 'newest', p_limit: 20, p_offset: 0, p_seller_id: null });
  check(r, { 'search ok': (x) => x.status === 200 });
  let rows = [];
  try { rows = r.json() || []; } catch (e) { /* not json: counted as a failed check above */ }
  sleep(1 + Math.random() * 3);

  for (let i = 0; i < 3 && rows.length > 0; i++) {
    const id = pick(rows).id;
    const d = http.get(`${BASE}/rest/v1/public_listings?select=*&id=eq.${id}`, { headers: H, tags: { name: 'open_listing' } });
    check(d, { 'listing opens': (x) => x.status === 200 });
    rpc('similar_listings', { p_listing_id: id, p_limit: 10 });
    sleep(2 + Math.random() * 4);
  }
}

function login(u) {
  const r = http.post(`${BASE}/auth/v1/token?grant_type=password`, JSON.stringify({ email: u.email, password: u.password }), { headers: H, tags: { name: 'signin' } });
  if (r.status === 429) refused.add(1);
  check(r, { 'signed in': (x) => x.status === 200 });
  return r.status === 200 ? r.json() : null;
}

// Many people signing in at once (a launch-day burst).
export function signin() {
  const s = login(pick(users));
  if (!s) return;
  const auth = { ...H, Authorization: `Bearer ${s.access_token}` };
  const n = http.get(`${BASE}/rest/v1/notifications?select=id,title,read_at&order=created_at.desc&limit=20`, { headers: auth, tags: { name: 'my_notifications' } });
  check(n, { 'notifications load': (x) => x.status === 200 });
}

// Photo uploads. The storage rules only accept <your user id>/<a listing of yours>/<n>.jpg, so each test user needs a draft
// listing (the script finds it). Refusals are counted, not hidden.
const PHOTO = new Uint8Array(180 * 1024).map((_, i) => (i * 31) % 251).buffer;
export function upload() {
  const u = pick(users);
  const s = login(u);
  if (!s) return;
  let listingId = u.listing_id;
  if (!listingId) {
    const mine = http.get(`${BASE}/rest/v1/listings?select=id&status=eq.draft&seller_id=eq.${s.user.id}&limit=1`,
      { headers: { ...H, Authorization: `Bearer ${s.access_token}` }, tags: { name: 'my_draft' } });
    try { listingId = (mine.json() || [])[0].id; } catch (e) { return; }
  }
  const path = `${s.user.id}/${listingId}/${Math.floor(Math.random() * 1e9)}.jpg`;
  const r = http.post(`${BASE}/storage/v1/object/listing-images/${path}`, PHOTO, {
    headers: { apikey: KEY, Authorization: `Bearer ${s.access_token}`, 'Content-Type': 'image/jpeg' }, tags: { name: 'upload_photo' } });
  check(r, { 'photo accepted': (x) => x.status === 200 });
  sleep(2);
}
