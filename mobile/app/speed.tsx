import { useCallback, useState } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';
import { useFocusEffect } from 'expo-router';

import { Button, Notice, SectionTitle } from '../src/components/ui';
import { formatEntry, speedEntries, type SpeedEntry } from '../src/lib/speedLog';
import { colors, spacing } from '../src/theme';

// Open to everyone. Shows how long this phone's requests to YOUcart took since the app opened, so a slow start can be
// explained with real numbers. Nothing here is saved or sent anywhere; take a screenshot to share it.
export default function SpeedReport() {
  const [rows, setRows] = useState<SpeedEntry[]>([]);
  const refresh = useCallback(() => setRows(speedEntries()), []);
  useFocusEffect(refresh);

  const slowest = [...rows].filter((r) => r.ms !== null).sort((a, b) => (b.ms ?? 0) - (a.ms ?? 0)).slice(0, 5);

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Notice>Open the app, wait until it looks ready, then open this page and send a screenshot to the YOUcart team. Nothing here is sent anywhere by itself.</Notice>
      <Button title="Refresh" variant="secondary" onPress={refresh} />
      <SectionTitle>Slowest five</SectionTitle>
      {slowest.length === 0 ? <Text style={styles.text}>Nothing recorded yet.</Text> : slowest.map((r, i) => <Text key={`s${i}`} style={styles.line}>{formatEntry(r)}</Text>)}
      <SectionTitle>Everything, in order</SectionTitle>
      {rows.map((r, i) => <Text key={`a${i}`} style={styles.line} selectable>{formatEntry(r)}</Text>)}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.sm },
  text: { fontSize: 15, color: colors.text },
  line: { fontSize: 12, color: colors.text, lineHeight: 17 },
});
