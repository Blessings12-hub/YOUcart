import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { FlatList, Pressable, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../src/auth/AuthProvider';
import { Notice } from '../../src/components/ui';
import { listConversations, type ConversationSummary } from '../../src/features/chat/api';
import { badgeText } from '../../src/domain/unread';
import { refreshUnread, useUnread } from '../../src/features/chat/unread';
import { fetchMyTickets } from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { DAY, readSnapshot, writeSnapshot } from '../../src/lib/snapshot';
import { colors, spacing } from '../../src/theme';

export default function MessagesScreen() {
  const router = useRouter();
  const { userId } = useAuth();
  const [items, setItems] = useState<ConversationSummary[]>([]);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  const unread = useUnread();
  const [supportNew, setSupportNew] = useState(0);

  // Show the last list at once while the fresh one loads (kept per person, wiped on sign-out).
  useEffect(() => {
    if (!userId) return;
    let alive = true;
    void readSnapshot<ConversationSummary[]>(`messages.${userId}`, DAY).then((saved) => {
      if (alive && saved) { setItems((cur) => (cur.length === 0 ? saved : cur)); setLoading(false); }
    });
    return () => { alive = false; };
  }, [userId]);

  const load = useCallback(async () => {
    if (!userId) return;
    try {
      const fresh = await listConversations(userId);
      setItems(fresh);
      void writeSnapshot(`messages.${userId}`, fresh);
      void refreshUnread();
      fetchMyTickets().then((t) => setSupportNew(t.filter((x) => x.unreadReply).length)).catch(() => setSupportNew(0));
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setLoading(false);
    }
  }, [userId]);

  useFocusEffect(
    useCallback(() => {
      load();
    }, [load]),
  );

  return (
    <View style={styles.screen}>
      {error ? (
        <View style={{ padding: spacing.lg }}>
          <Notice tone="error">{error}</Notice>
        </View>
      ) : null}
      <FlatList
        data={items}
        keyExtractor={(item) => item.id}
        refreshing={loading}
        onRefresh={load}
        contentContainerStyle={{ flexGrow: 1 }}
        ListHeaderComponent={(
          <Pressable accessibilityRole="button" style={[styles.row, styles.support]} onPress={() => router.push('/support')}>
            <View style={styles.top}>
              <Text style={[styles.name, supportNew > 0 ? styles.bold : null]}>YOUcart Support</Text>
              {supportNew > 0 ? <View style={styles.badge}><Text style={styles.badgeText}>{badgeText(supportNew)}</Text></View> : null}
            </View>
            <Text style={styles.listing} numberOfLines={1}>Ask the helper, message our team or call</Text>
          </Pressable>
        )}
        renderItem={({ item }) => (
          <Pressable accessibilityRole="button" style={styles.row} onPress={() => router.push(`/chat/${item.id}`)}>
            <View style={styles.top}>
              <Text style={[styles.name, unread.byChat[item.id] ? styles.bold : null]}>{item.otherName}</Text>
              {unread.byChat[item.id] ? <View style={styles.badge}><Text style={styles.badgeText}>{badgeText(unread.byChat[item.id] ?? 0)}</Text></View> : null}
            </View>
            <Text style={styles.listing} numberOfLines={1}>
              {item.listingTitle}
            </Text>
          </Pressable>
        )}
        ListEmptyComponent={
          loading ? null : (
            <View style={styles.empty}>
              <Text style={styles.emptyTitle}>No messages yet</Text>
              <Text style={styles.emptyText}>Open a listing and tap Message seller to start a chat.</Text>
            </View>
          )
        }
      />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  row: { padding: spacing.lg, backgroundColor: colors.surface, borderBottomWidth: 1, borderBottomColor: colors.border, gap: 2 },
  name: { fontSize: 16, fontWeight: '600', color: colors.text },
  listing: { fontSize: 14, color: colors.muted },
  top: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: spacing.sm },
  bold: { fontWeight: '800' },
  support: { backgroundColor: colors.primarySoft },
  badge: { minWidth: 22, height: 22, borderRadius: 11, paddingHorizontal: 6, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.primary },
  badgeText: { color: '#fff', fontSize: 12, fontWeight: '700' },
  empty: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: spacing.xl, gap: spacing.xs },
  emptyTitle: { fontSize: 18, fontWeight: '600', color: colors.text },
  emptyText: { color: colors.muted, textAlign: 'center' },
});
