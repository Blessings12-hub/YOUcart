// Changing a password, email or phone number is refused by Supabase while the account has two-factor
// switched on but this sign-in has not used it yet ("AAL2 session is required ...").
// These helpers decide when to ask for the 6-digit code first.

// True when the person has an authenticator app set up but has not typed a code in this session.
export function needsStepUp(currentLevel: string | null | undefined, nextLevel: string | null | undefined): boolean {
  return currentLevel !== 'aal2' && nextLevel === 'aal2';
}

// Recognises the Supabase message so the screen can ask for the code instead of showing a technical error.
export function isStepUpError(message: string): boolean {
  return /aal2|insufficient[_ ]aal|mfa.*(required|verif)/i.test(message);
}

export const STEP_UP_MESSAGE = 'For your safety, enter the 6-digit code from your authenticator app first, then try again.';
