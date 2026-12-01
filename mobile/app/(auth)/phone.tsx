import { Link } from 'expo-router';
import { useEffect, useState } from 'react';
import { KeyboardAvoidingView, Platform, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { Logo } from '../../src/components/Logo';
import { Button, Field, Notice } from '../../src/components/ui';
import { TERMS_VERSION } from '../../src/domain/legal';
import { useCaptcha } from '../../src/features/captcha/useCaptcha';
import { maskPhone, normalizeZambianNumber, parseOtp, resendWait } from '../../src/domain/phone';
import { useFlags } from '../../src/features/switches/useFlags';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, spacing } from '../../src/theme';

// Sign in or create an account with a phone number and an SMS code. Hidden until the owner switches it on.
export default function PhoneSignIn() {
  const flags = useFlags();
  const [number, setNumber] = useState('');
  const [phone, setPhone] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [agreed, setAgreed] = useState(false);
  const [sentAt, setSentAt] = useState(0);
  const [now, setNow] = useState(Date.now());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const captcha = useCaptcha('phone_code');

  useEffect(() => {
    if (!phone) return;
    const timer = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(timer);
  }, [phone]);

  async function sendCode(target: string) {
    const check = captcha.problem();
    if (check) return setError(check);
    setBusy(true);
    setError('');
    const { error: failure } = await supabase.auth.signInWithOtp({
      phone: target,
      options: { shouldCreateUser: true, data: { accepted_terms_version: TERMS_VERSION }, ...captcha.options },
    });
    setBusy(false);
    captcha.reset();
    if (failure) return setError(friendlyError(failure));
    setPhone(target);
    setSentAt(Date.now());
    setNow(Date.now());
  }

  function start() {
    const parsed = normalizeZambianNumber(number);
    if ('error' in parsed) return setError(parsed.error);
    if (!agreed) return setError('Please agree to the Terms of Use and Privacy Notice to continue.');
    void sendCode(parsed.phone);
  }

  async function verify() {
    const parsed = parseOtp(code);
    if ('error' in parsed) return setError(parsed.error);
    setBusy(true);
    setError('');
    const { error: failure } = await supabase.auth.verifyOtp({ phone: phone!, token: parsed.code, type: 'sms' });
    setBusy(false);
    // On success the app notices the new session by itself and moves on.
    if (failure) setError(/expired|invalid/i.test(failure.message) ? 'That code is wrong or has expired. Check it, or ask for a new one.' : friendlyError(failure));
  }

  const wait = phone ? resendWait(sentAt, now) : 0;

  return (
    <SafeAreaView style={styles.screen}>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <ScrollView contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
          <View style={styles.hero}><Logo size={56} /></View>
          <Text style={styles.title}>Use my phone number</Text>

          {!flags['auth.phone.enabled'] ? (
            <>
              <Notice>Signing in with a phone number is not available yet. Please use your email for now.</Notice>
              <Link href="/sign-in" style={styles.link}>Back to sign in</Link>
            </>
          ) : (
            <>
              {error ? <Notice tone="error">{error}</Notice> : null}
              {!phone ? (
                <>
                  <Field label="Phone number" value={number} onChangeText={setNumber} keyboardType="phone-pad" autoComplete="tel" placeholder="0977 123 456" />
                  <Pressable accessibilityRole="checkbox" accessibilityState={{ checked: agreed }} onPress={() => setAgreed(!agreed)} style={styles.agree}>
                    <View style={[styles.box, agreed ? styles.boxOn : null]}>{agreed ? <Text style={styles.tick}>✓</Text> : null}</View>
                    <Text style={styles.agreeText}>
                      I agree to the <Link href="/legal/terms" style={styles.link}>Terms of Use</Link> and the <Link href="/legal/privacy" style={styles.link}>Privacy Notice</Link>.
                    </Text>
                  </Pressable>
                  {captcha.box}
                  <Button title="Send me a code" onPress={start} loading={busy} />
                  <Text style={styles.small}>We will text you a code. Your network may charge for receiving texts.</Text>
                </>
              ) : (
                <>
                  <Notice>We sent a code to {maskPhone(phone)}.</Notice>
                  <Field label="Code from the text message" value={code} onChangeText={setCode} keyboardType="number-pad" autoComplete="sms-otp" maxLength={8} />
                  <Button title="Confirm" onPress={verify} loading={busy} />
                  {captcha.box}
                  <Button
                    title={wait > 0 ? `Send a new code in ${wait}s` : 'Send a new code'}
                    variant="secondary"
                    disabled={wait > 0 || busy}
                    onPress={() => sendCode(phone)}
                  />
                  <Button title="Use a different number" variant="secondary" onPress={() => { setPhone(null); setCode(''); setError(''); }} />
                </>
              )}
              <Link href="/sign-in" style={styles.link}>Use email instead</Link>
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
  agree: { flexDirection: 'row', gap: spacing.sm, alignItems: 'flex-start' },
  agreeText: { flex: 1, color: colors.text, fontSize: 14 },
  box: { width: 22, height: 22, borderRadius: 6, borderWidth: 2, borderColor: colors.border, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.surface },
  boxOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  tick: { color: colors.onPrimary, fontWeight: '800' },
});
