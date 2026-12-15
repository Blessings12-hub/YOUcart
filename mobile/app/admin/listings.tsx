import { useLiveRefresh } from '../../src/hooks/useLiveRefresh';
import { useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, StyleSheet, Text, View } from 'react-native';

import { ReviewCard } from '../../src/components/ReviewCard';
import { Notice } from '../../src/components/ui';
import type { Reason } from '../../src/domain/moderation';
import { fetchPendingListings, fetchReviewReasons, type QueuedListing } from '../../src/features/admin/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

// The review queue. Each listing gets the full review card: photos, seller facts, four checks, proof and call tools,
// and three decisions (approve, needs changes, turn down). A reason from a fixed list is required to say no.
export default function ListingQueue() {
  const [items, setItems] = useState<QueuedListing[]>([]);
  const [reasons, setReasons] = useState<Reason[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    try {
      const [list, r] = await Promise.all([fetchPendingListings(), fetchReviewReasons()]);
      setItems(list);
      setReasons(r);
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setLoading(false);
    }
  }, []);

  useFocusEffect(useCallback(() => { void load(); }, [load]));

  useLiveRefresh(load, 15000);

  return (
    <View style={styles.screen}>
      {error ? <View style={{ padding: spacing.lg }}><Notice tone="error">{error}</Notice></View> : null}
      <FlatList
        data={items}
        keyExtractor={(i) => i.id}
        refreshing={loading}
        onRefresh={load}
        contentContainerStyle={{ padding: spacing.lg, gap: spacing.md, flexGrow: 1 }}
        ListEmptyComponent={loading ? null : <Text style={styles.empty}>Nothing is waiting for review.</Text>}
        renderItem={({ item }) => <ReviewCard item={item} reasons={reasons} onDone={load} />}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  empty: { textAlign: 'center', color: colors.muted, marginTop: spacing.xl },
});
