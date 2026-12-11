import { StyleSheet, Text, View } from 'react-native';

import { colors, radius, spacing } from '../theme';
import { Button } from './ui';

// Shown right after an application is sent, so the end of the form feels finished.
export function SentCard({ what, onDone }: { what: string; onDone: () => void }) {
  return (
    <View style={styles.card} accessibilityLiveRegion="polite">
      <Text style={styles.tick}>✓</Text>
      <Text style={styles.title}>You're all set</Text>
      <Text style={styles.text}>Your {what} is sent. Our team will look at it and we will tell you when it moves. You do not need to do anything else for now.</Text>
      <Button title="Back to my account" onPress={onDone} />
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 2, borderColor: colors.primary, padding: spacing.lg, gap: spacing.sm, alignItems: 'center' },
  tick: { fontSize: 36, color: colors.primary, fontWeight: '800' },
  title: { fontSize: 20, fontWeight: '800', color: colors.text },
  text: { fontSize: 14, color: colors.muted, textAlign: 'center' },
});
