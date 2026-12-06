export type AuthMethod = 'email' | 'phone';
export type AuthMode = 'in' | 'up';

// Where each choice on the sign-in / create-account picker goes. Phone uses one screen that takes the mode.
export function authRoute(method: AuthMethod, mode: AuthMode): { pathname: '/sign-in' | '/sign-up' | '/phone'; params?: { mode: AuthMode } } {
  if (method === 'phone') return { pathname: '/phone', params: { mode } };
  return { pathname: mode === 'in' ? '/sign-in' : '/sign-up' };
}
