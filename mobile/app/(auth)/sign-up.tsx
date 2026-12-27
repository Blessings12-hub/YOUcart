import { Link } from 'expo-router';
import { useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { AuthShell } from '../../src/components/AuthShell';
import { Button, Field, Notice, PasswordField } from '../../src/components/ui';
import { fetchLegalList } from '../../src/features/legal/api';
import { useCaptcha } from '../../src/features/captcha/useCaptcha';
import { passwordProblem } from '../../src/domain/password';
import { authRedirectUrl } from '../../src/lib/authRedirect';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, spacing } from '../../src/theme';

export default function SignUp() {
  const [name, setName] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [sent, setSent] = useState(false);
  const [agreed, setAgreed] = useState(false);
  const captcha = useCaptcha('sign_up');

  async function signUp() {
    setError('');
    if (name.trim().length < 2) return setError('Enter the name other people will see.');
    if (!/^\S+@\S+\.\S+$/.test(email.trim())) return setError('Enter a valid email address.');
    const weak = passwordProblem(password, email);
    if (weak) return setError(weak);
    if (!agreed) return setError('Please agree to the Terms of Use and Privacy Notice to create an account.');

    const check = captcha.problem();
    if (check) return setError(check);

    // The Terms version the person is agreeing to now (read before signing up, so it works for visitors). Their acceptance is
    // recorded in the database the first time they are signed in.
    const termsVersion = await fetchLegalList().then((l) => String(l.find((d) => d.docType === 'terms')?.version ?? '')).catch(() => '');
    setBusy(true);
    const { data, error: failure } = await supabase.auth.signUp({
      email: email.trim(),
      password,
      options: { data: { display_name: name.trim(), accepted_terms_version: termsVersion }, emailRedirectTo: authRedirectUrl('/'), ...captcha.options },
    });
    setBusy(false);
    captcha.reset();

    if (failure) return setError(friendlyError(failure));
    // With email confirmation switched on there is no session yet.
    if (!data.session) setSent(true);
  }

  return (
    <AuthShell method="email" mode="up" title="Create your account" subtitle="Set up your account to buy and sell on YOUcart.">
          {sent ? (
            <>
              <Notice>We sent a link to {email.trim()}. Open it to confirm your email, then come back and sign in.</Notice>
              <Link href="/sign-in" style={styles.link}>Go to sign in</Link>
            </>
          ) : (
            <>
              {error ? <Notice tone="error">{error}</Notice> : null}
              <Field required label="Your name" value={name} onChangeText={setName} autoComplete="name" maxLength={60} />
              <Field
                label="Email"
                value={email}
                onChangeText={setEmail}
                autoCapitalize="none"
                autoComplete="email"
                keyboardType="email-address"
              />
              <PasswordField
                label="Password"
                value={password}
                onChangeText={setPassword}
                autoComplete="new-password"
              />
              <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: agreed }} onPress={() => setAgreed(!agreed)} style={styles.agree}>
                <View style={[styles.box, agreed ? styles.boxOn : null]}>{agreed ? <Text style={styles.tick}>✓</Text> : null}</View>
                <Text style={styles.agreeText}>
                  I agree to the <Link href="/legal/terms" style={styles.link}>Terms of Use</Link> and the <Link href="/legal/privacy" style={styles.link}>Privacy Notice</Link>.
                </Text>
              </Pressable>
              {captcha.box}
              <Button title="Create account" onPress={signUp} loading={busy} />
            </>
          )}
    </AuthShell>
  );
}

const styles = StyleSheet.create({
  link: { color: colors.primary, fontWeight: '600' },
  agree: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  box: { width: 24, height: 24, borderRadius: 6, borderWidth: 2, borderColor: colors.border, alignItems: 'center', justifyContent: 'center' },
  boxOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  tick: { color: '#fff', fontWeight: '800' },
  agreeText: { flex: 1, color: colors.text, fontSize: 14, lineHeight: 20 },
});
