// Which database this copy of the app is allowed to talk to. Decided here so it can be tested without a phone.
//
// There are two Supabase projects: LIVE (real people, real data) and TEST (practice data, safe to break).
// A TEST copy of the app (a preview web link or an internal test build) must never touch LIVE, and a LIVE copy must never
// touch TEST. These checks stop the app and show a clear message if the two get mixed up.

export const LIVE_PROJECT_REF = 'dbjyvwmrlijibsxtzjuz';
export const TEST_PROJECT_REF = 'dknmyaemcbrkhxvxcpgb';

export type AppEnv = 'live' | 'test';

// Anything that is not exactly "test" counts as live, because the real app is built without any label.
export function appEnvOf(raw: string | undefined | null): AppEnv {
  return raw?.trim().toLowerCase() === 'test' ? 'test' : 'live';
}

// Check 1, instant, from the address the app was built with.
export function addressProblem(env: AppEnv, url: string | undefined | null): string | null {
  const u = (url ?? '').toLowerCase();
  if (env === 'test' && u.includes(LIVE_PROJECT_REF)) {
    return 'This TEST copy of YOUcart is pointed at the LIVE database. It has been stopped so no real data is touched.';
  }
  if (env === 'live' && u.includes(TEST_PROJECT_REF)) {
    return 'This LIVE copy of YOUcart is pointed at the TEST database. It has been stopped so real people do not end up in test data.';
  }
  return null;
}

// Check 2, from what the database itself says it is (the app_environment function). Unknown answers never block:
// an older database without the function must not lock people out.
export function databaseProblem(env: AppEnv, databaseSays: unknown): string | null {
  if (databaseSays !== 'live' && databaseSays !== 'test') return null;
  if (databaseSays === env) return null;
  return env === 'test'
    ? 'This TEST copy of YOUcart is connected to a database that says it is LIVE. It has been stopped so no real data is touched.'
    : 'This LIVE copy of YOUcart is connected to a database that says it is TEST. It has been stopped.';
}

export const TEST_LABEL = 'TEST VERSION · practice data only';
