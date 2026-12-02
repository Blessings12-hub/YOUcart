import { Link } from 'expo-router';
import { useRef, useState } from 'react';
import { KeyboardAvoidingView, Platform, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { Logo } from '../../src/components/Logo';
import { Button, Field, Notice, PasswordField } from '../../src/components/ui';
import { useFlags } from '../../src/features/switches/useFlags';
import { useCaptcha } from '../../src/features/captcha/useCaptcha';
import { signInWait } from '../../src/domain/password';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, spacing } from '../../src/theme';

export default function SignIn() {
  const flags = useFlags();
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
    const { error: failure } = await supabase.auth.resetPasswordForEmail(email.trim(), { captchaToken: captcha.options?.captchaToken });
    captcha.reset();
    if (failure) setError(friendlyError(failure));
    else setInfo('If an account exists for that email, a reset link is on its way.');
  }

  return (
    <SafeAreaView style={styles.screen}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          <View style={styles.hero}>
            <Logo size={72} stacked />
            <Text style={styles.tagline}>Buy. Sell. Deliver.</Text>
          </View>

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
          <PasswordField label="Password" value={password} onChangeText={setPassword} autoComplete="password" />

          {captcha.box}
          <Button title="Sign in" onPress={signIn} loading={busy} />
          <Button title="Forgot password" variant="secondary" onPress={forgotPassword} />
          {flags['auth.phone.enabled'] && flags['sms.verification.enabled'] ? <Link href="/phone" style={styles.link}>Use my phone number instead</Link> : null}

          <Text style={styles.footer}>
            New here? <Link href="/sign-up" style={styles.link}>Create an account</Link>
          </Text>
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.xl, gap: spacing.lg, flexGrow: 1, justifyContent: 'center' },
  hero: { alignItems: 'center', backgroundColor: colors.primarySoft, borderRadius: 28, paddingVertical: spacing.xl, paddingHorizontal: spacing.lg, gap: spacing.sm },
  tagline: { fontSize: 16, color: colors.muted },
  footer: { textAlign: 'center', color: colors.muted, marginTop: spacing.md },
  link: { color: colors.primary, fontWeight: '600' },
});
