import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, StyleSheet, Text, View } from 'react-native';

import { DecisionRow } from '../../src/components/DecisionList';
import { Notice } from '../../src/components/ui';
import { decideAudit, fetchAuditSample, type AuditItem } from '../../src/features/admin/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// A weekly random sample of approved listings, checked again by a moderator who did not approve them.
// This is how we catch mistakes and approvals that were too quick.
export default function AuditSample() {
  const [items, setItems] = useState<AuditItem[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    try { setItems(await fetchAuditSample(10)); setError(''); } catch (e) { setError(friendlyError(e)); } finally { setLoading(false); }
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  return (
    <View style={styles.screen}>
      {error ? <View style={{ padding: spacing.lg }}><Notice tone="error">{error}</Notice></View> : null}
      <FlatList
        data={items} keyExtractor={(i) => i.reviewId} refreshing={loading} onRefresh={load}
        contentContainerStyle={{ padding: spacing.lg, gap: spacing.md, flexGrow: 1 }}
        ListHeaderComponent={<Text style={styles.intro}>Look at these approved listings again. Mark any that should not have been approved; they go back to review.</Text>}
        ListEmptyComponent={loading ? null : <Text style={styles.empty}>Nothing to check right now.</Text>}
        renderItem={({ item }) => (
          <DecisionRow
            title={item.title} price={item.price} seller={item.seller} photos={item.photos}
            lines={[item.automatic ? 'Approved automatically (trusted seller)' : 'Approved by a moderator']}
            yesLabel="Looks fine" noLabel="Should not have been approved" noteRequiredFor="no"
            onDecide={async (ok, note) => { await decideAudit(item.reviewId, ok, note); await load(); }}
          />
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  intro: { fontSize: 14, color: colors.muted },
  empty: { textAlign: 'center', color: colors.muted, marginTop: spacing.xl },
});
