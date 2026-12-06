import { useCallback, useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { fetchMyPhone, saveMyPhone } from '../features/account-hub/api';
import { useFlags } from '../features/switches/useFlags';
import { formatLocalNumber, maskPhone, normalizeZambianNumber, parseOtp, resendWait } from '../domain/phone';
import { STEP_UP_MESSAGE, isStepUpError } from '../domain/stepUp';
import { friendlyError } from '../lib/errors';
import { supabase } from '../lib/supabase';
import { colors, radius, spacing } from '../theme';
import { StepUpCard } from './StepUpCard';
import { Button, Field, Notice } from './ui';

// Links a verified phone number to the account the person is already signed in with (one account per person).
// It does nothing but explain itself while the switch "SMS verification codes" is off, so no text is ever sent by accident.
// Calls onChange(true) when the number on this account is verified.
// `stepUp` shows the two-factor code box when the account needs it. A screen that already shows its own (Security and login) turns it off.
export function PhoneVerifyCard({ onChange, stepUp = true, onNeedsStepUp }: { onChange?: (verified: boolean) => void; stepUp?: boolean; onNeedsStepUp?: () => void }) {
  const flags = useFlags();
  const smsOn = flags['sms.verification.enabled'];
  const [verified, setVerified] = useState<string | null>(null);
  const [number, setNumber] = useState('');
  const [pending, setPending] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [sentAt, setSentAt] = useState(0);
  const [now, setNow] = useState(Date.now());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [done, setDone] = useState('');
  const [recheck, setRecheck] = useState(0);

  const load = useCallback(async () => {
    try {
      // Ask the server which number is verified for this account.
      const { data } = await supabase.auth.getUser();
      const confirmed = smsOn && data.user?.phone && data.user.phone_confirmed_at ? `+${data.user.phone.replace(/^\+/, '')}` : null;
      setVerified(confirmed);
      onChange?.(confirmed !== null);
      if (!confirmed) {
        const saved = await fetchMyPhone().catch(() => null);
        if (saved) setNumber(formatLocalNumber(saved));
      }
    } catch (e) { console.error('[phone] could not load', e); }
  }, [onChange, smsOn]);
  useEffect(() => { void load(); }, [load]);
  useEffect(() => {
    if (!pending) return;
    const t = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(t);
  }, [pending]);

  async function send(target: string) {
    setBusy(true); setError(''); setDone('');
    // (The CAPTCHA is not used here: the person is already signed in, and Supabase rate limits protect the sending.)
    // updateUser links the number to THIS account after the code is confirmed. It never makes a second account.
    const { error: failure } = await supabase.auth.updateUser({ phone: target });
    setBusy(false);
    if (failure) {
      if (isStepUpError(failure.message)) { setRecheck((n) => n + 1); onNeedsStepUp?.(); return setError(STEP_UP_MESSAGE); }
      return setError(/already|registered|exists|taken/i.test(failure.message)
        ? 'This number is already linked to another account.' : friendlyError(failure));
    }
    setPending(target); setSentAt(Date.now()); setNow(Date.now());
  }

  function start() {
    const parsed = normalizeZambianNumber(number);
    if ('error' in parsed) return setError(parsed.error);
    void send(parsed.phone);
  }

  async function confirm() {
    const parsed = parseOtp(code);
    if ('error' in parsed) return setError(parsed.error);
    setBusy(true); setError('');
    const { error: failure } = await supabase.auth.verifyOtp({ phone: pending!, token: parsed.code, type: 'phone_change' });
    if (failure) {
      setBusy(false);
      return setError(/expired|invalid/i.test(failure.message) ? 'That code is wrong or has expired. Check it, or ask for a new one.' : friendlyError(failure));
    }
    // Keep the private copy used by the team in step with the verified number.
    await saveMyPhone(pending).catch(() => undefined);
    await supabase.auth.refreshSession().catch(() => undefined);
    setBusy(false); setPending(null); setCode(''); setDone('Your phone number is verified.');
    await load();
  }

  const wait = pending ? resendWait(sentAt, now) : 0;

  return (
    <View style={styles.card}>
      <Text accessibilityRole="header" style={styles.title}>Verify your phone number</Text>
      {stepUp ? <StepUpCard recheck={recheck} /> : null}
      {error ? <Notice tone="error">{error}</Notice> : null}
      {done ? <Notice>{done}</Notice> : null}
      {verified ? (
        <Notice>{`Your number ${maskPhone(verified)} is verified and linked to this account.`}</Notice>
      ) : !smsOn ? (
        <Text style={styles.text}>
          Checking phone numbers by text message is not switched on yet. You can still save your number in your profile.
          We will ask you to verify it here once it is.
        </Text>
      ) : !pending ? (
        <>
          <Text style={styles.text}>We will text a code to your number and link it to this account. Your network may charge for receiving texts.</Text>
          <Field label="Phone number" value={number} onChangeText={setNumber} keyboardType="phone-pad" autoComplete="tel" placeholder="0977 123 456" />
          <Button title="Send me a code" onPress={start} loading={busy} />
        </>
      ) : (
        <>
          <Notice>{`We sent a code to ${maskPhone(pending)}.`}</Notice>
          <Field label="Code from the text message" value={code} onChangeText={setCode} keyboardType="number-pad" autoComplete="sms-otp" maxLength={8} />
          <Button title="Confirm" onPress={confirm} loading={busy} />
          <Button title={wait > 0 ? `Send a new code in ${wait}s` : 'Send a new code'} variant="secondary" disabled={wait > 0 || busy} onPress={() => send(pending)} />
          <Button title="Use a different number" variant="secondary" onPress={() => { setPending(null); setCode(''); setError(''); }} />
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
