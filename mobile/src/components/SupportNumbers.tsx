import Ionicons from '@expo/vector-icons/Ionicons';
import { useEffect, useState } from 'react';
import { Linking, Pressable, StyleSheet, Text, View } from 'react-native';

import { telHref } from '../domain/supportChat';
import { fetchSupportContacts, type SupportContact } from '../features/support/api';
import { colors, radius, spacing } from '../theme';

// The support phone numbers staff have entered. Tap a number to call. If none are set yet, it says so honestly.
export function SupportNumbers() {
  const [rows, setRows] = useState<SupportContact[] | null>(null);
  useEffect(() => { fetchSupportContacts().then(setRows).catch(() => setRows([])); }, []);
  if (rows === null) return null;
  return (
    <View style={styles.card}>
      <Text style={styles.title}>Talk to a person</Text>
      {rows.length === 0 ? (
        <Text style={styles.hint}>Support phone numbers will appear here soon. You can message our team in the meantime.</Text>
      ) : rows.map((r) => (
        <Pressable key={r.id} accessibilityRole="button" accessibilityLabel={`Call ${r.label} on ${r.phone}`} style={styles.row} onPress={() => { void Linking.openURL(telHref(r.phone)); }}>
          <Ionicons name="call-outline" size={20} color={colors.primary} />
          <View style={{ flex: 1 }}>
            <Text style={styles.label}>{r.label}</Text>
            <Text style={styles.phone}>{r.phone}</Text>
            {r.hours ? <Text style={styles.hint}>{r.hours}</Text> : null}
          </View>
        </Pressable>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
  title: { fontSize: 15, fontWeight: '700', color: colors.text },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingVertical: 4 },
  label: { fontSize: 15, fontWeight: '600', color: colors.text },
  phone: { fontSize: 15, color: colors.primary },
  hint: { fontSize: 13, color: colors.muted },
});
