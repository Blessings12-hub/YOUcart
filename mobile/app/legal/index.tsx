import { useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { ActivityIndicator, Pressable, ScrollView, StyleSheet, Text } from 'react-native';

import { formatDay } from '../../src/components/LegalView';
import { Notice } from '../../src/components/ui';
import { fetchLegalList, type LegalListItem } from '../../src/features/legal/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// Open to everyone, including visitors who are not signed in.
export default function LegalIndex() {
  const router = useRouter();
  const [items, setItems] = useState<LegalListItem[] | null>(null);
  const [error, setError] = useState('');
  useEffect(() => { fetchLegalList().then(setItems).catch((e) => setError(friendlyError(e))); }, []);

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {!items && !error ? <ActivityIndicator color={colors.primary} /> : null}
      {items && items.length === 0 ? <Notice>The legal documents are not published yet. Please check again soon.</Notice> : null}
      {items?.map((d) => (
        <Pressable key={d.docType} accessibilityRole="button" onPress={() => router.push(`/legal/${d.docType}` as never)} style={styles.card}>
          <Text style={styles.title}>{d.title}</Text>
          <Text style={styles.summary}>{d.summary}</Text>
          <Text style={styles.meta}>Version {d.version} · from {formatDay(d.effectiveFrom)}</Text>
        </Pressable>
      ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.lg, gap: spacing.xs, borderWidth: 1, borderColor: colors.border },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  summary: { fontSize: 14, color: colors.muted },
  meta: { fontSize: 12, color: colors.muted },
});
