import { STEP_UP_MESSAGE, isStepUpError } from '../domain/stepUp';

// Supabase errors are plain objects with a message, not Error instances.
// Messages written in our own database functions are already readable and pass through.
// Anything that looks technical is replaced.
export function friendlyError(error: unknown): string {
  let message = '';
  if (error instanceof Error) message = error.message;
  else if (typeof error === 'object' && error !== null && 'message' in error) {
    message = String((error as { message: unknown }).message);
  }

  const code = typeof error === 'object' && error !== null && 'code' in error ? String((error as { code: unknown }).code) : '';

  if (!message) return 'Something went wrong. Please try again.';
  // The database function the app asked for is not there (an update has not been applied yet).
  if (code === 'PGRST202' || code === '42883' || /could not find the function/i.test(message)) {
    return 'This part of YOUcart is being updated. Please try again in a few minutes.';
  }
  // Two-factor is on but this sign-in has not used it yet (Supabase "AAL2 session is required ...").
  if (isStepUpError(message)) return STEP_UP_MESSAGE;
  if (/timed out|timeout|aborted/i.test(message)) {
    return 'The connection is slow right now. Please try again in a moment.';
  }
  if (/network request failed|failed to fetch|fetch failed|load failed|networkerror/i.test(message)) {
    return 'Check your internet connection and try again.';
  }
  if (/HTTP (502|503|504)|bad gateway|service unavailable|gateway time-?out/i.test(message)) {
    return 'YOUcart is busy or the network dropped. Please try again in a moment.';
  }
  if (/row-level security|permission denied|jwt/i.test(message)) {
    return 'You do not have permission to do that.';
  }
  if (/violates check constraint/i.test(message)) {
    return 'One of your answers is too short or too long. Please check your answers and try again.';
  }
  if (/duplicate key|violates|syntax|relation |column /i.test(message)) {
    return 'Something went wrong. Please try again.';
  }
  return message;
}

// Says which step failed, so a person is not told "check your internet" when the problem was somewhere else.
// A message written by our own database functions is already specific and passes through unchanged. A vague one
// (network, busy, unknown) gets the step in front of it: "Photo 2 of 3 did not upload. Check your internet connection and try again."
export function stepError(step: string, error: unknown): Error {
  const friendly = friendlyError(error);
  const vague = friendly === 'Something went wrong. Please try again.'
    || friendly.startsWith('Check your internet')
    || friendly.startsWith('The connection is slow')
    || friendly.startsWith('YOUcart is busy')
    || friendly.startsWith('One of your answers');
  return new Error(vague ? `${step} ${friendly}` : friendly);
}
