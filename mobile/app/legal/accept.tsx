import { useRouter } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Notice } from '../../src/components/ui';
import { acceptLegal, fetchLegalPending, type LegalPending } from '../../src/features/legal/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// Shown to a signed-in person whose current Terms or Privacy Notice they have not accepted yet
// (new accounts, and everyone again after a material change). The app sends them here until they accept.
export default function AcceptLegal() {
  const router = useRouter();
  const [items, setItems] = useState<LegalPending[] | null>(null);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const load = useCallback(() => { fetchLegalPending().then(setItems).catch((e) => setError(friendlyError(e))); }, []);
  useEffect(load, [load]);
  useEffect(() => { if (items && items.length === 0) router.replace('/'); }, [items, router]);

  async function accept() {
    if (!items) return;
    setBusy(true);
    setError('');
    try {
      for (const d of items) await acceptLegal(d.docType, d.version, d.version > 1 ? 'update' : 'sign_in');
      router.replace('/');
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setBusy(false);
    }
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Text style={styles.title}>Please read and accept</Text>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {!items && !error ? <ActivityIndicator color={colors.primary} /> : null}
      {items?.map((d) => (
        <View key={d.docType} style={styles.card}>
          <Text style={styles.name}>{d.title} (version {d.version})</Text>
          <Text style={styles.summary}>{d.changeNote && d.version > 1 ? `What changed: ${d.changeNote}` : d.summary}</Text>
          <Button title="Read it" variant="secondary" compact onPress={() => router.push(`/legal/${d.docType}` as never)} />
        </View>
      ))}
      {items && items.length > 0 ? (
        <>
          <Text style={styles.summary}>Accepting records the version and the date against your account. You need to accept to keep using YOUcart.</Text>
          <Button title="I have read and accept" onPress={accept} loading={busy} />
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.xl, gap: spacing.lg, flexGrow: 1, justifyContent: 'center' },
  title: { fontSize: 24, fontWeight: '700', color: colors.text },
  card: { backgroundColor: colors.surface, borderRadius: 14, padding: spacing.lg, gap: spacing.sm, borderWidth: 1, borderColor: colors.border },
  name: { fontSize: 16, fontWeight: '700', color: colors.text },
  summary: { fontSize: 14, color: colors.muted, lineHeight: 20 },
});
