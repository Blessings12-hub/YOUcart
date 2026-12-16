import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Notice } from '../../src/components/ui';
import { OUTCOME_LABEL } from '../../src/domain/guided';
import { fetchConflicts, type ConflictRow } from '../../src/features/guided/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// Technical admins only: guided steps that failed, or where the officer's own view was better than the answers.
export default function VerificationConflicts() {
  const router = useRouter();
  const [rows, setRows] = useState<ConflictRow[] | null>(null);
  const [error, setError] = useState('');

  useFocusEffect(useCallback(() => {
    fetchConflicts().then((r) => { setRows(r); setError(''); }).catch((e) => { setRows([]); setError(friendlyError(e)); });
  }, []));

  const open = (r: ConflictRow) => {
    if (r.subject_type === 'seller_application') router.push(`/trust/seller-application/${r.subject_id}`);
    else if (r.subject_type === 'business_application') router.push(`/trust/business-application/${r.subject_id}`);
    else router.push('/admin/listings');
  };

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Text style={styles.title}>Checks that did not match</Text>
      <Text style={styles.text}>Steps that failed, or where the officer said it passed but the answers disagreed. Newest first.</Text>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {rows === null ? <ActivityIndicator color={colors.primary} /> : null}
      {rows && rows.length === 0 && !error ? <Text style={styles.text}>Nothing to look at. No step has failed or conflicted.</Text> : null}
      {rows?.map((r) => (
        <Pressable key={r.id} accessibilityRole="button" onPress={() => open(r)} style={styles.card}>
          <Text style={styles.name}>{r.title}</Text>
          <Text style={styles.meta}>{r.officer} · {new Date(r.at).toLocaleString('en-GB')}</Text>
          <Text style={[styles.meta, r.conflict && styles.bad]}>
            Result: {OUTCOME_LABEL[r.outcome] ?? r.outcome}{r.conflict ? ` (officer said ${OUTCOME_LABEL[r.claimed ?? ''] ?? r.claimed})` : ''}
          </Text>
          {(r.reasons ?? []).map((x) => <Text key={x} style={styles.text}>• {x}</Text>)}
        </Pressable>
      ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  title: { fontSize: 22, fontWeight: '700', color: colors.text },
  text: { fontSize: 14, lineHeight: 20, color: colors.muted },
  card: { gap: 2, padding: spacing.md, borderRadius: radius.md, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  name: { fontSize: 16, fontWeight: '700', color: colors.text },
  meta: { fontSize: 14, color: colors.muted },
  bad: { color: '#b3261e', fontWeight: '600' },
});
