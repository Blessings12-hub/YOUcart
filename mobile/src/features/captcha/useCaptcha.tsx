import { useCallback, useState } from 'react';
import { Text, View } from 'react-native';

import { TurnstileWidget } from '../../components/TurnstileWidget';
import { Button } from '../../components/ui';
import { captchaHelp, captchaOptions, captchaProblem, siteKey, type CaptchaAction } from '../../domain/turnstile';
import { colors, spacing } from '../../theme';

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
  const [failure, setFailure] = useState<string | null>(null);

  const reset = useCallback(() => {
    setToken(null);
    setFailure(null);
    setNonce((n) => n + 1);
  }, []);

  const onToken = useCallback((t: string | null) => {
    setToken(t);
    if (t) setFailure(null);
  }, []);
  const onError = useCallback((code: string) => setFailure(code || 'unknown'), []);

  return {
    needed,
    options: captchaOptions(token),
    problem: () => captchaProblem(needed, token),
    reset,
    box: needed ? (
      <View style={{ gap: spacing.sm }}>
        <TurnstileWidget key={nonce} action={action} onToken={onToken} onError={onError} />
        {failure ? (
          <View style={{ gap: spacing.sm }}>
            <Text style={{ color: colors.danger, fontSize: 14, lineHeight: 20 }}>{captchaHelp(failure === 'unknown' ? null : failure)}</Text>
            <Text style={{ color: colors.muted, fontSize: 12 }}>Check code: {failure}</Text>
            <Button title="Try the check again" variant="secondary" onPress={reset} />
          </View>
        ) : null}
      </View>
    ) : null,
  };
}
