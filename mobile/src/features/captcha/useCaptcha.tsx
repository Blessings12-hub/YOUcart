import { useCallback, useState } from 'react';

import { TurnstileWidget } from '../../components/TurnstileWidget';
import { captchaOptions, captchaProblem, siteKey, type CaptchaAction } from '../../domain/turnstile';

// One security check for one form.
//   const captcha = useCaptcha('sign_in');
//   ...before sending:  const problem = captcha.problem(); if (problem) return setError(problem);
//   ...send with:       captcha.options
//   ...after sending (success or not): captcha.reset()   (a token works only once)
//   ...in the form:     {captcha.box}
export function useCaptcha(action: CaptchaAction) {
  const needed = siteKey() !== null;
  const [token, setToken] = useState<string | null>(null);
  const [nonce, setNonce] = useState(0);

  const reset = useCallback(() => {
    setToken(null);
    setNonce((n) => n + 1);
  }, []);

  return {
    needed,
    options: captchaOptions(token),
    problem: () => captchaProblem(needed, token),
    reset,
    box: needed ? <TurnstileWidget key={nonce} action={action} onToken={setToken} /> : null,
  };
}
