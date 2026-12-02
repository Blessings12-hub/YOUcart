import { Pressable, StyleSheet, Text, View } from 'react-native';

import { colors, radius, spacing } from '../theme';

// A grouped list for staff hubs: a small heading, then one white card whose rows each have a title, a one-line
// description and an arrow. Used instead of a wall of big buttons, so a page of 10 links stays easy to scan.
export type MenuGroupItem = { key: string; title: string; note?: string; onPress: () => void };

export function MenuGroup({ title, items: raw }: { title: string; items: (MenuGroupItem | null | false)[] }) {
  // A row the person's role may not use is passed as null and simply left out.
  const items = raw.filter((x): x is MenuGroupItem => !!x);
  if (items.length === 0) return null;
  return (
    <View style={styles.section}>
      <Text accessibilityRole="header" style={styles.sectionTitle}>{title}</Text>
      <View style={styles.group}>
        {items.map((item, i) => (
          <Pressable
            key={item.key}
            accessibilityRole="button"
            accessibilityLabel={item.note ? `${item.title}. ${item.note}` : item.title}
            onPress={item.onPress}
            style={({ pressed }) => [styles.row, i > 0 && styles.divider, pressed && { backgroundColor: colors.primarySoft }]}
          >
            <View style={{ flex: 1 }}>
              <Text style={styles.rowTitle}>{item.title}</Text>
              {item.note ? <Text style={styles.rowNote}>{item.note}</Text> : null}
            </View>
            <Text style={styles.chevron} accessibilityElementsHidden>›</Text>
          </Pressable>
        ))}
      </View>
    </View>
  );
}

// Small rounded labels, for example the staff roles a person holds.
export function Pills({ labels }: { labels: string[] }) {
  return (
    <View style={styles.pillRow}>
      {labels.map((l) => (
        <View key={l} style={styles.pill}><Text style={styles.pillText}>{l}</Text></View>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  section: { gap: spacing.sm },
  sectionTitle: { fontSize: 13, fontWeight: '700', letterSpacing: 0.6, textTransform: 'uppercase', color: colors.muted },
  group: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  row: { flexDirection: 'row', alignItems: 'center', paddingVertical: 14, paddingHorizontal: spacing.md, gap: spacing.sm, minHeight: 56 },
  divider: { borderTopWidth: 1, borderTopColor: colors.border },
  rowTitle: { fontSize: 16, fontWeight: '600', color: colors.text },
  rowNote: { fontSize: 13, lineHeight: 18, color: colors.muted, marginTop: 2 },
  chevron: { fontSize: 24, color: colors.muted },
  pillRow: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  pill: { backgroundColor: colors.primarySoft, borderRadius: 999, paddingHorizontal: 12, paddingVertical: 4 },
  pillText: { fontSize: 13, fontWeight: '700', color: colors.primaryDark },
});
