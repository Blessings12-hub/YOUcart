import { useCallback, useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { cleanTotpCode } from '../domain/admin';
import { needsStepUp } from '../domain/stepUp';
import { confirmCode, fetchAssurance, verifiedFactorId } from '../features/admin/api';
import { friendlyError } from '../lib/errors';
import { colors, radius, spacing } from '../theme';
import { Button, Field, Notice } from './ui';

// Shown only to people who have two-factor sign-in (an authenticator app) switched on but have not typed a code in this session.
// Supabase refuses to change a password, email or phone number until they do. Once the code is accepted the card hides itself.
// `recheck` can be bumped by a parent to look again, for example after a change was refused.
export function StepUpCard({ recheck = 0, onChange }: { recheck?: number; onChange?: (unlocked: boolean) => void }) {
  const [needed, setNeeded] = useState(false);
  const [factorId, setFactorId] = useState<string | null>(null);
  const [code, setCode] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      const level = await fetchAssurance();
      const required = needsStepUp(level.currentLevel, level.nextLevel);
      setNeeded(required);
      setFactorId(required ? await verifiedFactorId() : null);
      onChange?.(!required);
    } catch (e) {
      // If this cannot be checked, stay out of the way; the change itself will explain if a code is needed.
      console.error('[step-up] could not check', e);
    }
  }, [onChange]);
  useEffect(() => { void load(); }, [load, recheck]);

  async function submit() {
    if (!factorId) return;
    setBusy(true); setError('');
    try {
      await confirmCode(factorId, cleanTotpCode(code));
      setCode('');
      await load();
    } catch (e) {
      setError(/invalid|expired|incorrect/i.test(String((e as { message?: unknown })?.message ?? ''))
        ? 'That code is wrong or has expired. Open your authenticator app and try the new code.'
        : friendlyError(e));
    } finally {
      setBusy(false);
    }
  }

  if (!needed) return null;

  return (
    <View style={styles.card}>
      <Text accessibilityRole="header" style={styles.title}>Confirm it is you</Text>
      <Text style={styles.text}>
        Two-factor sign-in is on for this account. To change your phone number, email or password, type the 6-digit code from your authenticator app first.
      </Text>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {factorId ? (
        <>
          <Field label="6-digit code" value={code} onChangeText={(v) => setCode(cleanTotpCode(v))} keyboardType="number-pad" maxLength={6} autoComplete="one-time-code" />
          <Button title="Confirm code" onPress={submit} loading={busy} disabled={cleanTotpCode(code).length !== 6} />
        </>
      ) : (
        <Notice tone="warning">No authenticator app was found on this account. Sign out and sign in again, then try once more.</Notice>
      )}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
  title: { fontSize: 17, fontWeight: '700', color: colors.text },
  text: { fontSize: 15, lineHeight: 22, color: colors.text },
});
