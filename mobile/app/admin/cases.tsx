import { useRouter, useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, Pressable, StyleSheet, Text, View } from 'react-native';

import { Chip, Notice } from '../../src/components/ui';
import { caseKindLabel, replyByLabel } from '../../src/domain/supportChat';
import { fetchCaseOverview, fetchCases, type CaseOverview, type CaseRow } from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

const VIEWS = [
  { key: 'all', label: 'All open' },
  { key: 'mine', label: 'Mine' },
  { key: 'unassigned', label: 'Not taken' },
  { key: 'waiting', label: 'Waiting for reply' },
  { key: 'late', label: 'Late' },
];

export default function Cases() {
  const router = useRouter();
  const [view, setView] = useState('all');
  const [rows, setRows] = useState<CaseRow[]>([]);
  const [overview, setOverview] = useState<CaseOverview | null>(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);

  const load = useCallback(async () => {
    try {
      const [r, o] = await Promise.all([fetchCases(view), fetchCaseOverview()]);
      setRows(r); setOverview(o); setError('');
    } catch (e) { setError(friendlyError(e)); } finally { setLoading(false); }
  }, [view]);

  useFocusEffect(useCallback(() => { load(); }, [load]));

  return (
    <View style={styles.screen}>
      {error ? <View style={{ padding: spacing.lg }}><Notice tone="error">{error}</Notice></View> : null}
      {overview ? (
        <Text style={styles.summary}>
          {overview.open} open · {overview.unassigned} not taken · {overview.waitingOnUser} waiting for the person · {overview.lateFollowups} late
        </Text>
      ) : null}
      <View style={styles.chips}>
        {VIEWS.map((v) => <Chip key={v.key} label={v.label} selected={view === v.key} onPress={() => setView(v.key)} />)}
      </View>
      <FlatList
        data={rows}
        keyExtractor={(r) => r.id}
        refreshing={loading}
        onRefresh={load}
        contentContainerStyle={{ padding: spacing.lg, gap: spacing.md, flexGrow: 1 }}
        ListEmptyComponent={loading ? null : <Text style={styles.empty}>Nothing here. To start a conversation, open a listing, seller, report or dispute and use the contact button.</Text>}
        renderItem={({ item }) => (
          <Pressable accessibilityRole="button" style={styles.card} onPress={() => router.push({ pathname: '/admin/case/[id]', params: { id: item.id } })}>
            <Text style={styles.title}>{item.fromStaff ? caseKindLabel(item.kind) : 'Complaint'} · {item.subjectLabel ?? item.subject}</Text>
            <Text style={styles.meta}>
              {item.ref} · with {item.person} · {item.status.replace('_', ' ')}
              {item.assignedName ? ` · ${item.assignedName}` : ' · not taken'}
            </Text>
            {item.late ? <Text style={styles.late}>Late</Text> : replyByLabel(item.replyBy) ? <Text style={styles.meta}>{replyByLabel(item.replyBy)}</Text> : null}
          </Pressable>
        )}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  summary: { paddingHorizontal: spacing.lg, paddingTop: spacing.lg, color: colors.muted },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm, padding: spacing.lg },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: 4 },
  title: { fontWeight: '700', color: colors.text },
  meta: { color: colors.muted, fontSize: 13 },
  late: { color: colors.danger, fontWeight: '700' },
  empty: { color: colors.muted, textAlign: 'center', marginTop: spacing.xl },
});
