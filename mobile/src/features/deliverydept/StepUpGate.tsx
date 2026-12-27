import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Field, Notice } from '../../components/ui';
import { cleanTotpCode } from '../../domain/admin';
import { confirmCode, fetchAssurance, startEnrolment, verifiedFactorId } from '../admin/api';
import { friendlyError } from '../../lib/errors';
import { colors, spacing } from '../../theme';

// Delivery administrators and company managers must use two-step sign-in. The database refuses their actions without it;
// this screen is the friendly way to switch it on (or enter the code) and then shows the real screen.
export function StepUpGate({ children }: { children: ReactNode }) {
  const [state, setState] = useState<'loading' | 'ready' | 'enrol' | 'verify'>('loading');
  const [factorId, setFactorId] = useState<string | null>(null);
  const [secret, setSecret] = useState('');
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      const level = await fetchAssurance();
      if (level.currentLevel === 'aal2') { setState('ready'); return; }
      if (level.nextLevel === 'aal2') { setFactorId(await verifiedFactorId()); setState('verify'); return; }
      setState('enrol');
    } catch (e) {
      setError(friendlyError(e));
    }
  }, []);
  useEffect(() => { void load(); }, [load]);

  async function begin() {
    setBusy(true); setError('');
    try { const r = await startEnrolment(); setFactorId(r.factorId); setSecret(r.secret); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }
  async function submit() {
    if (!factorId) return;
    setBusy(true); setError('');
    try { await confirmCode(factorId, cleanTotpCode(code)); setCode(''); setSecret(''); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  if (state === 'ready') return <>{children}</>;
  if (state === 'loading') return <View style={styles.center}>{error ? <Notice tone="error">{error}</Notice> : <ActivityIndicator color={colors.primary} />}</View>;
  const enrolling = state === 'enrol';
  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      {error ? <Notice tone="error">{error}</Notice> : null}
      <Text style={styles.title}>{enrolling ? 'Set up two-step sign-in' : 'Enter your sign-in code'}</Text>
      <Text style={styles.text}>
        {enrolling
          ? 'Delivery work handles other people\'s money and private details, so it stays locked until two-step sign-in is on. Use an authenticator app such as Google Authenticator.'
          : 'Open your authenticator app and type the 6-digit code for YOUcart.'}
      </Text>
      {enrolling && !secret ? <Button title="Start setup" onPress={begin} loading={busy} /> : null}
      {enrolling && secret ? (
        <View style={styles.box}>
          <Text style={styles.text}>In your authenticator app, choose to add an account by typing a key, then enter this key:</Text>
          <Text selectable style={styles.secret}>{secret}</Text>
          <Text style={styles.text}>Then type the 6-digit code the app shows.</Text>
        </View>
      ) : null}
      {(!enrolling || secret) && factorId ? (
        <>
          <Field label="6-digit code" value={code} onChangeText={(v) => setCode(cleanTotpCode(v))} keyboardType="number-pad" maxLength={6} autoComplete="one-time-code" />
          <Button title="Confirm" onPress={submit} loading={busy} disabled={cleanTotpCode(code).length !== 6} />
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  center: { flex: 1, padding: spacing.lg, justifyContent: 'center', backgroundColor: colors.background },
  title: { color: colors.text, fontSize: 20, fontWeight: '700' },
  text: { color: colors.text },
  box: { gap: spacing.sm },
  secret: { color: colors.text, fontWeight: '700', fontSize: 16 },
});
