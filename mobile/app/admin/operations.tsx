import { Link, useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';

import { SectionTitle } from '../../src/components/ui';
import {
  DAILY_LABELS, fetchDailySummary, fetchSellerPerformance, fetchSignInSignals, fetchStaffActivity,
  type DailySummary, type SellerPerformance, type SignInSignal, type StaffActivity,
} from '../../src/features/launch/operations';
import { colors, radius, spacing } from '../../src/theme';

// Today at a glance, plus three reports that only some staff roles may open. A section the database refuses is left out.
export default function Operations() {
  const [daily, setDaily] = useState<DailySummary | null>(null);
  const [signIns, setSignIns] = useState<SignInSignal[] | null>(null);
  const [activity, setActivity] = useState<StaffActivity[] | null>(null);
  const [sellers, setSellers] = useState<SellerPerformance[] | null>(null);
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    const [d, s, a, p] = await Promise.all([fetchDailySummary(), fetchSignInSignals(1), fetchStaffActivity(7), fetchSellerPerformance(90)]);
    setDaily(d); setSignIns(s); setActivity(a); setSellers(p); setLoading(false);
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  if (loading) return <ActivityIndicator style={{ marginTop: spacing.xl }} color={colors.primary} />;

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content} refreshControl={<RefreshControl refreshing={false} onRefresh={load} />}>
      {daily ? (
        <>
          <SectionTitle>Today ({String(daily.date)})</SectionTitle>
          <View style={styles.grid}>
            {DAILY_LABELS.filter(([k]) => daily[k] !== undefined).map(([k, label]) => (
              <View key={k} style={styles.tile}>
                <Text style={styles.value}>{String(Math.round(Number(daily[k]) * 100) / 100)}</Text>
                <Text style={styles.label}>{label}</Text>
              </View>
            ))}
          </View>
        </>
      ) : <Text style={styles.small}>The daily summary could not be loaded. Pull down to try again.</Text>}

      {signIns ? (
        <>
          <SectionTitle>Unusual sign-ins (last 24 hours)</SectionTitle>
          {signIns.length === 0 ? <Text style={styles.small}>Nothing unusual.</Text> : null}
          {signIns.map((s) => (
            <Link key={s.userId} href={`/trust/user/${s.userId}`} style={styles.row}>
              <Text style={styles.rowTitle}>{s.name}: {s.signal}</Text>
              <Text style={styles.small}>{s.sessions} sign-ins from {s.addresses} addresses. Last {new Date(s.lastSignIn).toLocaleString()}</Text>
            </Link>
          ))}
        </>
      ) : null}

      {activity ? (
        <>
          <SectionTitle>What staff did (last 7 days)</SectionTitle>
          {activity.map((a) => (
            <View key={a.staffId} style={styles.row}>
              <Text style={styles.rowTitle}>{a.name}</Text>
              <Text style={styles.small}>{a.listingDecisions} listing decisions · {a.ticketReplies} ticket replies · {a.auditActions} recorded actions{a.lastActive ? ` · last ${new Date(a.lastActive).toLocaleString()}` : ' · no activity'}</Text>
            </View>
          ))}
        </>
      ) : null}

      {sellers ? (
        <>
          <SectionTitle>Sellers with the most problems (last 90 days)</SectionTitle>
          {sellers.length === 0 ? <Text style={styles.small}>No orders yet.</Text> : null}
          {sellers.map((s) => (
            <Link key={s.sellerId} href={`/seller/${s.sellerId}`} style={styles.row}>
              <Text style={styles.rowTitle}>{s.name}</Text>
              <Text style={styles.small}>{s.orders} orders · {s.completed} done · {s.cancelled} cancelled by seller{s.cancelRate != null ? ` (${s.cancelRate}%)` : ''} · {s.disputes} disputes{s.rating != null ? ` · rating ${s.rating} (${s.reviews})` : ''}</Text>
            </Link>
          ))}
        </>
      ) : null}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  grid: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  tile: { width: '48%', backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: 4 },
  value: { fontSize: 24, fontWeight: '800', color: colors.text },
  label: { fontSize: 13, color: colors.muted },
  row: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: 4 },
  rowTitle: { fontSize: 15, fontWeight: '700', color: colors.text },
  small: { fontSize: 13, color: colors.muted },
});
