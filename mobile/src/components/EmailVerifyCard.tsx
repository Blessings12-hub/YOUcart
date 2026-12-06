import { useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { resendConfirmation } from '../features/account-hub/api';
import { useCaptcha } from '../features/captcha/useCaptcha';
import { isStepUpError } from '../domain/stepUp';
import { friendlyError } from '../lib/errors';
import { supabase } from '../lib/supabase';
import { colors, radius, spacing } from '../theme';
import { StepUpCard } from './StepUpCard';
import { Button, Field, Notice } from './ui';

// "Verify your email address" step for people applying to sell. The phone step is PhoneVerifyCard. Calls onChange(true) once the email is confirmed.
export function EmailVerifyCard({ onChange }: { onChange?: (confirmed: boolean) => void }) {
  const { session } = useAuth();
  const email = session?.user.email ?? '';
  const [newEmail, setNewEmail] = useState('');
  const [confirmed, setConfirmed] = useState(!!session?.user.email_confirmed_at);
  const [busy, setBusy] = useState('');
  const [error, setError] = useState('');
  const [done, setDone] = useState('');
  const [recheck, setRecheck] = useState(0);
  const captcha = useCaptcha('password_reset');

  useEffect(() => { onChange?.(confirmed); }, [confirmed, onChange]);

  async function check() {
    setBusy('check'); setError(''); setDone('');
    try {
      // Ask the server, not the copy kept on the phone, because the link may have been opened on another device.
      const { data, error: e } = await supabase.auth.getUser();
      if (e) throw e;
      const ok = !!data.user?.email_confirmed_at;
      setConfirmed(ok);
      if (ok) await supabase.auth.refreshSession().catch(() => undefined);
      else setDone('Not confirmed yet. Open the email we sent you and tap the link, then check again.');
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(''); }
  }

  // People who joined with a phone number have no email yet: let them add one. A confirmation link is sent to it.
  async function addEmail() {
    const value = newEmail.trim();
    if (!/^\S+@\S+\.\S+$/.test(value)) return setError('Enter a valid email address.');
    setBusy('add'); setError(''); setDone('');
    try {
      const { error: e } = await supabase.auth.updateUser({ email: value });
      if (e) throw e;
      setDone(`We sent a confirmation link to ${value}. Tap it, then come back and press the button below.`);
    } catch (e) { if (isStepUpError(String((e as { message?: unknown })?.message ?? ''))) setRecheck((n) => n + 1); setError(friendlyError(e)); } finally { setBusy(''); }
  }

  async function resend() {
    setError(''); setDone('');
    const problem = captcha.problem();
    if (problem) { setError(problem); return; }
    setBusy('resend');
    try {
      await resendConfirmation(email, captcha.options?.captchaToken);
      setDone('We sent a new confirmation email. Check your inbox and spam folder.');
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(''); captcha.reset(); }
  }

  return (
    <View style={styles.card}>
      <Text accessibilityRole="header" style={styles.title}>Verify your email address</Text>
      {!email ? (
        <>
          <Text style={styles.text}>You joined with your phone number. Add an email address to apply to sell. We will send it a confirmation link.</Text>
          <StepUpCard recheck={recheck} />
          {error ? <Notice tone="error">{error}</Notice> : null}
          {done ? <Notice>{done}</Notice> : null}
          <Field label="Email" value={newEmail} onChangeText={setNewEmail} autoCapitalize="none" autoComplete="email" keyboardType="email-address" />
          <Button title="Send the confirmation link" loading={busy === 'add'} onPress={addEmail} />
          <Button title="I have confirmed it" variant="secondary" loading={busy === 'check'} onPress={check} />
        </>
      ) : confirmed ? (
        <Notice>{`Your email address ${email} is confirmed.`}</Notice>
      ) : (
        <>
          <Text style={styles.text}>We sent a link to {email}. Tap it, then come back and press the button below.</Text>
          {error ? <Notice tone="error">{error}</Notice> : null}
          {done ? <Notice>{done}</Notice> : null}
          {captcha.box}
          <Button title="I have confirmed it" loading={busy === 'check'} onPress={check} />
          <Button title="Send the email again" variant="secondary" loading={busy === 'resend'} onPress={resend} />
        </>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
  title: { fontSize: 17, fontWeight: '700', color: colors.text },
  text: { fontSize: 15, lineHeight: 22, color: colors.text },
});
