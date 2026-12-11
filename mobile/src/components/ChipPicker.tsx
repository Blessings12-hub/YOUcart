import { type ReactNode, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { pickVisible, type PickItem } from '../domain/pick';
import { colors, spacing } from '../theme';
import { Chip, Field } from './ui';

// Choose from a long list without a wall of buttons: a few choices, a search box, and "Show all".
export function ChipPicker<Id extends string | number>({
  items, selected, onToggle, noun, limit = 12, leading,
}: { items: PickItem<Id>[]; selected: Id[]; onToggle: (id: Id) => void; noun: string; limit?: number; leading?: ReactNode }) {
  const [query, setQuery] = useState('');
  const [all, setAll] = useState(false);
  const { visible, hidden } = pickVisible(items, query, selected, limit, all);
  return (
    <View style={{ gap: spacing.sm }}>
      {items.length > limit ? <Field label={`Search ${noun}`} value={query} onChangeText={setQuery} autoCapitalize="none" /> : null}
      <View style={styles.row}>
        {leading}
        {visible.map((i) => <Chip key={String(i.id)} label={i.label} selected={selected.includes(i.id)} onPress={() => onToggle(i.id)} />)}
      </View>
      {query && visible.length === 0 ? <Text style={styles.hint}>Nothing matches "{query.trim()}".</Text> : null}
      {hidden > 0 ? (
        <Pressable accessibilityRole="button" onPress={() => setAll(true)}><Text style={styles.more}>Show all {hidden + visible.length} {noun}</Text></Pressable>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  row: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  more: { color: colors.primary, fontWeight: '700', paddingVertical: spacing.sm },
  hint: { color: colors.muted, fontSize: 13 },
});
