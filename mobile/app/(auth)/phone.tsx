import { Link, useLocalSearchParams } from 'expo-router';
import { useState } from 'react';
import { KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { AuthPicker } from '../../src/components/AuthPicker';
import { Logo } from '../../src/components/Logo';
import { Button, Field, Notice, PasswordField } from '../../src/components/ui';
import { normalizeZambianNumber } from '../../src/domain/phone';
import { fetchLegalList } from '../../src/features/legal/api';
import { passwordProblem } from '../../src/domain/password';
import { useCaptcha } from '../../src/features/captcha/useCaptcha';
import { useFlags } from '../../src/features/switches/useFlags';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, spacing } from '../../src/theme';

// Create an account or sign in with a phone number and a password. No text message is sent: numbers are not confirmed
// until a text message company is connected (Staff, Switches). Hidden until the owner switches phone accounts on.
export default function PhoneAccount() {
  const flags = useFlags();
  const { mode: modeParam } = useLocalSearchParams<{ mode?: string }>();
  const mode: 'in' | 'up' = modeParam === 'up' ? 'up' : 'in';
  const [name, setName] = useState('');
  const [number, setNumber] = useState('');
  const [password, setPassword] = useState('');
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const captcha = useCaptcha(mode === 'up' ? 'sign_up' : 'sign_in');

  async function submit() {
    setError('');
    const parsed = normalizeZambianNumber(number);
    if ('error' in parsed) return setError(parsed.error);
    if (mode === 'up') {
      if (name.trim().length < 2) return setError('Enter the name other people will see.');
      const weak = passwordProblem(password, parsed.phone);
      if (weak) return setError(weak);
      if (!agreed) return setError('Please agree to the Terms of Use and Privacy Notice to create an account.');
    } else if (!password) {
      return setError('Enter your password.');
    }
    const check = captcha.problem();
    if (check) return setError(check);

    const termsVersion = await fetchLegalList().then((l) => String(l.find((d) => d.docType === 'terms')?.version ?? '')).catch(() => '');
    setBusy(true);
    const result = mode === 'up'
      ? await supabase.auth.signUp({
          phone: parsed.phone,
          password,
          options: { data: { display_name: name.trim(), accepted_terms_version: termsVersion }, ...captcha.options },
        })
      : await supabase.auth.signInWithPassword({ phone: parsed.phone, password, options: captcha.options });
    setBusy(false);
    captcha.reset();

    if (result.error) {
      const wrongLogin = mode === 'in' && /invalid login|credentials/i.test(result.error.message);
      const taken = mode === 'up' && /already|registered|exists/i.test(result.error.message);
      return setError(wrongLogin ? 'That number and password do not match.'
        : taken ? 'This number already has an account. Sign in instead.' : friendlyError(result.error));
    }
    // On success the app notices the new session by itself and moves on. If creating the account gave no session, the
    // phone sign-in setting in Supabase is not finished yet.
    if (mode === 'up' && !result.data.session) setError('Your account was created but could not be opened yet. Please try signing in.');
  }

  const off = !flags['auth.phone.enabled'];

  return (
    <SafeAreaView style={styles.screen}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          <View style={styles.hero}><Logo size={56} /></View>
          <AuthPicker method="phone" mode={mode} />
          <Text style={styles.title}>{mode === 'up' ? 'Create an account with your number' : 'Sign in with your number'}</Text>

          {off ? (
            <>
              <Notice>Phone number accounts are not available yet. Please use your email for now.</Notice>
              <Link href="/sign-in" style={styles.link}>Back to sign in</Link>
            </>
          ) : (
            <>
              {error ? <Notice tone="error">{error}</Notice> : null}
              {mode === 'up' ? (
                <Notice>Already have an account with your email? Do not create a new one. Sign in with your email, then open Settings, Security, Phone number to add this number to that account.</Notice>
              ) : null}
              {mode === 'up' ? <Field label="Your name" value={name} onChangeText={setName} autoComplete="name" maxLength={60} /> : null}
              <Field label="Phone number" value={number} onChangeText={setNumber} keyboardType="phone-pad" autoComplete="tel" placeholder="0977 123 456" />
              <PasswordField label="Password" value={password} onChangeText={setPassword} autoComplete={mode === 'up' ? 'new-password' : 'password'} />
              {mode === 'up' ? (
                <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: agreed }} onPress={() => setAgreed(!agreed)} style={styles.agree}>
                  <View style={[styles.box, agreed ? styles.boxOn : null]}>{agreed ? <Text style={styles.tick}>✓</Text> : null}</View>
                  <Text style={styles.agreeText}>
                    I agree to the <Link href="/legal/terms" style={styles.link}>Terms of Use</Link> and the <Link href="/legal/privacy" style={styles.link}>Privacy Notice</Link>.
                  </Text>
                </Pressable>
              ) : null}
              {captcha.box}
              <Button title={mode === 'up' ? 'Create account' : 'Sign in'} onPress={submit} loading={busy} />
              <Text style={styles.small}>
                {mode === 'up'
                  ? 'Your number is not checked by text message yet. To sell on YOUcart you will also need to confirm an email address.'
                  : 'Forgot your password? Sign in with your email instead, or ask support.'}
              </Text>
            </>
          )}
        </ScrollView>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.xl, gap: spacing.lg, flexGrow: 1, justifyContent: 'center' },
  hero: { alignItems: 'center', backgroundColor: colors.primarySoft, borderRadius: 28, paddingVertical: spacing.lg },
  title: { fontSize: 22, fontWeight: '800', color: colors.text },
  link: { color: colors.primary, fontWeight: '600', textAlign: 'center' },
  small: { fontSize: 13, color: colors.muted, textAlign: 'center' },
  agree: { flexDirection: 'row', gap: spacing.sm, alignItems: 'center' },
  agreeText: { flex: 1, fontSize: 14, color: colors.text },
  box: { width: 22, height: 22, borderRadius: 6, borderWidth: 2, borderColor: colors.border, alignItems: 'center', justifyContent: 'center' },
  boxOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  tick: { color: '#fff', fontWeight: '800' },
});
