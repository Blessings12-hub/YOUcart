import { useRef, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { AuthShell } from '../../src/components/AuthShell';
import { Button, Field, Notice, PasswordField } from '../../src/components/ui';
import { useCaptcha } from '../../src/features/captcha/useCaptcha';
import { signInWait } from '../../src/domain/password';
import { authRedirectUrl } from '../../src/lib/authRedirect';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, spacing } from '../../src/theme';

export default function SignIn() {
  const failures = useRef<number[]>([]);
  const captcha = useCaptcha('sign_in');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [info, setInfo] = useState('');

  async function signIn() {
    setError('');
    setInfo('');
    if (!email.trim() || !password) {
      setError('Enter your email and password.');
      return;
    }
    const wait = signInWait(failures.current);
    if (wait > 0) {
      setError(`Too many tries. Please wait ${wait} seconds and try again.`);
      return;
    }
    const check = captcha.problem();
    if (check) {
      setError(check);
      return;
    }
    setBusy(true);
    const { error: failure } = await supabase.auth.signInWithPassword({ email: email.trim(), password, options: captcha.options });
    setBusy(false);
    captcha.reset();
    if (failure) {
      if (failure.message === 'Invalid login credentials') failures.current = [...failures.current, Date.now()].slice(-10);
      setError(failure.message === 'Invalid login credentials' ? 'That email and password do not match.' : friendlyError(failure));
    }
  }

  async function forgotPassword() {
    setError('');
    setInfo('');
    if (!email.trim()) {
      setError('Enter your email above first.');
      return;
    }
    const check = captcha.problem();
    if (check) {
      setError(check);
      return;
    }
    const { error: failure } = await supabase.auth.resetPasswordForEmail(email.trim(), { captchaToken: captcha.options?.captchaToken, redirectTo: authRedirectUrl('/reset-password') });
    captcha.reset();
    if (failure) setError(friendlyError(failure));
    else setInfo('If an account exists for that email, a reset link is on its way.');
  }

  return (
    <AuthShell method="email" mode="in" title="Welcome back" subtitle="Sign in to pick up where you left off.">
          {error ? <Notice tone="error">{error}</Notice> : null}
          {info ? <Notice>{info}</Notice> : null}

          <Field
            label="Email"
            value={email}
            onChangeText={setEmail}
            autoCapitalize="none"
            autoComplete="email"
            keyboardType="email-address"
          />
          <View style={{ gap: spacing.sm }}>
            <PasswordField label="Password" value={password} onChangeText={setPassword} autoComplete="password" />
            <Pressable accessibilityRole="button" onPress={forgotPassword} style={styles.forgot}><Text style={styles.forgotText}>Forgot your password?</Text></Pressable>
          </View>

          {captcha.box}
          <Button title="Sign in" onPress={signIn} loading={busy} />

    </AuthShell>
  );
}

const styles = StyleSheet.create({
  forgot: { alignSelf: 'flex-end', paddingVertical: 4 },
  forgotText: { color: colors.primary, fontWeight: '700' },
});
