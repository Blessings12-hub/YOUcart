import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, StyleSheet, Text, View } from 'react-native';

import { DecisionRow } from '../../src/components/DecisionList';
import { Notice } from '../../src/components/ui';
import { decideSecondReview, fetchSecondReviewQueue, type SecondReviewItem } from '../../src/features/admin/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// A verified seller's listing was turned down by one moderator. A different moderator must agree before it stands.
export default function SecondReview() {
  const [items, setItems] = useState<SecondReviewItem[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    try { setItems(await fetchSecondReviewQueue()); setError(''); } catch (e) { setError(friendlyError(e)); } finally { setLoading(false); }
  }, []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));

  return (
    <View style={styles.screen}>
      {error ? <View style={{ padding: spacing.lg }}><Notice tone="error">{error}</Notice></View> : null}
      <FlatList
        data={items} keyExtractor={(i) => i.reviewId} refreshing={loading} onRefresh={load}
        contentContainerStyle={{ padding: spacing.lg, gap: spacing.md, flexGrow: 1 }}
        ListHeaderComponent={<Text style={styles.intro}>You cannot decide your own turn-downs. If you agree the listing stays turned down; if you disagree it goes back to the review queue.</Text>}
        ListEmptyComponent={loading ? null : <Text style={styles.empty}>No turn-downs are waiting for a second look.</Text>}
        renderItem={({ item }) => (
          <DecisionRow
            title={item.title} price={item.price} seller={item.seller} photos={item.photos}
            lines={[`Reason given: ${item.reason ?? 'none'}`, item.note ? `Moderator note: ${item.note}` : '']. filter(Boolean)}
            yesLabel="I agree - keep it turned down" noLabel="I disagree - send back to the queue" noteRequiredFor="both"
            onDecide={async (agree, note) => { await decideSecondReview(item.reviewId, agree, note); await load(); }}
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
