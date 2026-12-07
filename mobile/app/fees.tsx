import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Notice, SectionTitle } from '../src/components/ui';
import { formatKwacha } from '../src/domain/money';
import { FEE_KIND_LABELS, feeMonths, feeWarning, type MyFees } from '../src/domain/switches';
import { fetchMyFees } from '../src/features/switches/api';
import { friendlyError } from '../src/lib/errors';
import { colors, radius, spacing } from '../src/theme';

const STATUS_WORDS: Record<string, string> = { accrued: 'To pay', collected: 'Paid', waived: 'Waived', voided: 'Cancelled' };

// What a seller owes YOUcart, month by month, and how to pay it. Buyers pay sellers directly, so fees are paid to YOUcart by hand.
export default function Fees() {
  const router = useRouter();
  const [fees, setFees] = useState<MyFees | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try {
      setFees(await fetchMyFees());
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setLoading(false);
    }
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  if (loading) return <ActivityIndicator style={{ marginTop: spacing.xl }} color={colors.primary} />;

  const warning = fees ? feeWarning(fees) : null;
  const months = fees ? feeMonths(fees.entries) : [];

  return (
    <ScrollView style={{ backgroundColor: colors.background }} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {warning ? <Notice tone={fees?.blocked ? 'error' : 'warning'}>{warning}</Notice> : null}

      <View style={styles.summary}>
        <View style={styles.summaryCol}>
          <Text style={styles.big}>{formatKwacha(fees?.owed ?? 0)}</Text>
          <Text style={styles.meta}>You owe</Text>
        </View>
        <View style={styles.summaryCol}>
          <Text style={styles.big}>{formatKwacha(fees?.paid ?? 0)}</Text>
          <Text style={styles.meta}>You have paid</Text>
        </View>
      </View>

      <SectionTitle>How to pay</SectionTitle>
      {fees?.payInstructions ? (
        <View style={styles.card}><Text style={styles.body}>{fees.payInstructions}</Text></View>
      ) : (
        <Notice>Payment details are not set up yet. If you owe something, ask us in Help and we will tell you how to pay.</Notice>
      )}
      <Text style={styles.meta}>After you pay, our team marks the fee as paid. This can take a little while, so keep your payment message.</Text>

      {months.length === 0 ? (
        <Notice>You do not owe anything and have no fees yet.</Notice>
      ) : (
        months.map((m) => (
          <View key={m.key} style={{ gap: spacing.sm }}>
            <SectionTitle>{m.label}</SectionTitle>
            <Text style={styles.meta}>To pay {formatKwacha(m.owed)} · Paid {formatKwacha(m.paid)}</Text>
            {m.entries.map((e) => (
              <View key={e.id} style={styles.row}>
                <View style={{ flex: 1 }}>
                  <Text style={styles.title}>{FEE_KIND_LABELS[e.kind] ?? e.kind}</Text>
                  {e.note ? <Text style={styles.meta}>{e.note}</Text> : null}
                </View>
                <View style={{ alignItems: 'flex-end' }}>
                  <Text style={styles.title}>{formatKwacha(e.amount)}</Text>
                  <Text style={[styles.meta, e.status === 'accrued' && styles.owing]}>{STATUS_WORDS[e.status] ?? e.status}</Text>
                </View>
              </View>
            ))}
          </View>
        ))
      )}

      <Button title="Ask for help with a fee" variant="secondary" onPress={() => router.push('/support' as never)} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  content: { padding: spacing.lg, gap: spacing.md, paddingBottom: spacing.xl * 2 },
  summary: { flexDirection: 'row', gap: spacing.md },
  summaryCol: { flex: 1, backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: 2 },
  big: { fontSize: 22, fontWeight: '800', color: colors.text },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg },
  row: { flexDirection: 'row', gap: spacing.md, backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md },
  title: { fontSize: 15, fontWeight: '700', color: colors.text },
  body: { fontSize: 15, color: colors.text, lineHeight: 22 },
  meta: { fontSize: 13, color: colors.muted },
  owing: { color: colors.danger, fontWeight: '700' },
});
