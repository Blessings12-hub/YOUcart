import Ionicons from '@expo/vector-icons/Ionicons';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { colors, radius, spacing } from '../theme';

// The strip at the very top of Home: where orders will be delivered, and a tap to change it.
export function DeliveryBar({ line, onPress }: { line: string | null; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={line ? `Deliver to ${line}. Tap to change` : 'Add your delivery location'}
      onPress={onPress}
      style={styles.bar}
    >
      <Ionicons name="location-outline" size={20} color={colors.primary} accessibilityElementsHidden />
      <View style={{ flex: 1 }}>
        <Text style={styles.small}>{line ? 'Deliver to' : 'Delivery location'}</Text>
        <Text style={styles.line} numberOfLines={1}>{line ?? 'Add where we should deliver'}</Text>
      </View>
      <Ionicons name="chevron-down" size={18} color={colors.muted} accessibilityElementsHidden />
    </Pressable>
  );
}

const styles = StyleSheet.create({
  bar: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, minHeight: 52, marginHorizontal: spacing.lg, marginTop: spacing.sm, paddingHorizontal: spacing.md, borderRadius: radius.md, backgroundColor: colors.primarySoft },
  small: { fontSize: 11, color: colors.muted },
  line: { fontSize: 15, fontWeight: '700', color: colors.primaryDark },
});

// The compact version for the top bar of Home: a small label over the place, so listings get the space.
// No coloured box and no cut-off sentence: when nothing is set it says "Set location".
export function LocationPill({ line, onPress }: { line: string | null; onPress: () => void }) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={line ? `Deliver to ${line}. Tap to change` : 'Set your delivery location'}
      onPress={onPress}
      hitSlop={6}
      style={pill.wrap}
    >
      <Ionicons name="location" size={20} color={colors.primary} accessibilityElementsHidden />
      <View style={{ flexShrink: 1 }}>
        <Text style={pill.label}>Deliver to</Text>
        <View style={pill.row}>
          <Text style={pill.text} numberOfLines={1}>{line ?? 'Set location'}</Text>
          <Ionicons name="chevron-down" size={14} color={colors.muted} accessibilityElementsHidden />
        </View>
      </View>
    </Pressable>
  );
}

const pill = StyleSheet.create({
  wrap: { flexDirection: 'row', alignItems: 'center', gap: 6, maxWidth: 220, paddingLeft: spacing.md, marginLeft: spacing.md, borderLeftWidth: StyleSheet.hairlineWidth, borderLeftColor: colors.border },
  label: { fontSize: 11, lineHeight: 13, color: colors.muted },
  row: { flexDirection: 'row', alignItems: 'center', gap: 3 },
  text: { flexShrink: 1, fontSize: 14, lineHeight: 18, fontWeight: '700', color: colors.text },
});
