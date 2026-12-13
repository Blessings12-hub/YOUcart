import { useLiveRefresh } from '../../src/hooks/useLiveRefresh';
import { MyMemberIds } from '../../src/components/MemberIds';
import { useFocusEffect, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { ActivityIndicator, Pressable, RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';

import { SupportNumbers } from '../../src/components/SupportNumbers';
import { Button, Notice, SectionTitle } from '../../src/components/ui';
import { customerStatusLabel } from '../../src/domain/support';
import { caseKindLabel, replyByLabel } from '../../src/domain/supportChat';
import { fetchMyTickets, type MyTicket } from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// Help. Start a chat with the AI helper, message our team, call, or open a conversation you already have.
// Messages that our team started about one of your listings, orders or accounts are listed first.
export default function SupportHome() {
  const router = useRouter();
  const [items, setItems] = useState<MyTicket[]>([]);
  const [loaded, setLoaded] = useState(false);
  const [error, setError] = useState('');
  const [refreshing, setRefreshing] = useState(false);

  const load = useCallback(() => (
    fetchMyTickets()
      .then((r) => { setItems(r); setError(''); })
      .catch((e) => setError(friendlyError(e)))
      .finally(() => setLoaded(true))
  ), []);
  useFocusEffect(useCallback(() => { void load(); }, [load]));
  useLiveRefresh(load, 8000);

  const fromTeam = items.filter((t) => t.fromStaff);
  const mine = items.filter((t) => !t.fromStaff);

  const row = (t: MyTicket) => (
    <Pressable key={t.id} style={[styles.card, t.unreadReply && styles.unread]} onPress={() => router.push(`/support/${t.id}`)} accessibilityRole="button">
      <Text style={styles.title}>{t.fromStaff ? `${caseKindLabel(t.kind)}${t.subjectLabel ? `: ${t.subjectLabel}` : ''}` : t.subject}</Text>
      <Text style={styles.meta}>{t.ref} · {customerStatusLabel(t.status)}{t.unreadReply ? ' · New message' : ''}</Text>
      {t.replyBy ? <Text style={styles.reply}>{replyByLabel(t.replyBy)}</Text> : null}
    </Pressable>
  );

  return (
    <ScrollView
      style={styles.screen}
      contentContainerStyle={styles.content}
      refreshControl={<RefreshControl refreshing={refreshing} onRefresh={() => { setRefreshing(true); load().finally(() => setRefreshing(false)); }} tintColor={colors.primary} />}
    >
      <MyMemberIds />
      {!loaded && !error ? <ActivityIndicator color={colors.primary} /> : null}
      {error ? <Notice tone="error">{error}</Notice> : null}
      <Button title="Chat with the YOUcart Assistant (AI)" onPress={() => router.push('/support/assistant')} />
      <Button title="Message our team" variant="secondary" onPress={() => router.push('/support/new')} />
      <SupportNumbers />
      {fromTeam.length > 0 ? <SectionTitle>Messages from YOUcart</SectionTitle> : null}
      {fromTeam.map(row)}
      <SectionTitle>Your conversations</SectionTitle>
      {loaded && mine.length === 0 ? <Text style={styles.empty}>You have not asked for help yet.</Text> : null}
      {mine.map(row)}
      <View style={{ height: spacing.lg }} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  empty: { color: colors.muted, textAlign: 'center' },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.md, gap: 4, borderWidth: 1, borderColor: colors.border },
  unread: { borderColor: colors.primary, borderWidth: 2 },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  meta: { fontSize: 13, color: colors.muted },
  reply: { fontSize: 13, color: colors.primary, fontWeight: '600' },
});
