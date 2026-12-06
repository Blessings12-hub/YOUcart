import Ionicons from '@expo/vector-icons/Ionicons';
import { Pressable, StyleSheet, Text } from 'react-native';

import { colors, radius, spacing } from '../theme';

// A small square-ish button with an icon over a short label. Several sit in a row instead of a tall stack of wide buttons.
export function ActionTile({ icon, label, onPress, disabled, active }: {
  icon: React.ComponentProps<typeof Ionicons>['name'];
  label: string;
  onPress: () => void;
  disabled?: boolean;
  active?: boolean;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={label}
      accessibilityState={{ disabled: !!disabled, selected: !!active }}
      disabled={disabled}
      onPress={onPress}
      style={({ pressed }) => [styles.tile, active && styles.active, disabled && { opacity: 0.45 }, pressed && { backgroundColor: colors.primarySoft }]}
    >
      <Ionicons name={icon} size={22} color={active ? colors.primaryDark : colors.primary} />
      <Text style={[styles.label, active && { color: colors.primaryDark }]} numberOfLines={1}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  tile: { flex: 1, minHeight: 64, alignItems: 'center', justifyContent: 'center', gap: 4, paddingHorizontal: 4, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  active: { backgroundColor: colors.primarySoft, borderColor: colors.primary },
  label: { fontSize: 12, fontWeight: '600', color: colors.text },
});
