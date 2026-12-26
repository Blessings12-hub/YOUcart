import { useCallback, useEffect, useState, type ReactNode } from 'react';
import { ActivityIndicator, StyleSheet, Text, View } from 'react-native';

import { friendlyError } from '../../lib/errors';
import { colors, radius, spacing } from '../../theme';
import { Notice } from '../../components/ui';

// Loads something when the screen opens and again on demand. Errors become a readable message.
export function useLoad<T>(work: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(true);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const run = useCallback(async () => {
    setLoading(true);
    try { setData(await work()); setError(''); } catch (e) { setError(friendlyError(e)); } finally { setLoading(false); }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, deps);
  useEffect(() => { void run(); }, [run]);
  return { data, error, loading, reload: run };
}

export function Loading({ loading, error }: { loading: boolean; error: string }) {
  if (loading) return <ActivityIndicator color={colors.primary} style={{ marginVertical: spacing.lg }} />;
  return error ? <Notice tone="error">{error}</Notice> : null;
}

export function Card({ title, lines, children }: { title: string; lines?: string[]; children?: ReactNode }) {
  return (
    <View style={styles.card}>
      <Text style={styles.title}>{title}</Text>
      {(lines ?? []).filter(Boolean).map((l, i) => <Text key={i} style={styles.line}>{l}</Text>)}
      {children}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderColor: colors.border, borderWidth: 1, borderRadius: radius.md, padding: spacing.md, gap: spacing.xs },
  title: { color: colors.text, fontWeight: '700', fontSize: 16 },
  line: { color: colors.muted, fontSize: 14 },
});
