import { StyleSheet, Text, View } from 'react-native';

import { clampStep } from '../domain/steps';
import { colors, spacing } from '../theme';
import { Button, ButtonRow } from './ui';

// "Step 2 of 5: About you" with a row of segments. The answers live in the screen, so moving between steps never loses anything.
export function StepHeader({ labels, step }: { labels: string[]; step: number }) {
  const at = clampStep(step, labels.length);
  return (
    <View accessibilityRole="progressbar" accessibilityValue={{ min: 1, max: labels.length, now: at + 1 }} style={{ gap: spacing.xs }}>
      <Text style={styles.label}>Step {at + 1} of {labels.length}: {labels[at]}</Text>
      <View style={styles.row}>
        {labels.map((l, i) => <View key={l} style={[styles.segment, i <= at && styles.segmentDone]} />)}
      </View>
    </View>
  );
}

export function StepButtons({ count, step, onStep, nextLabel }: { count: number; step: number; onStep: (n: number) => void; nextLabel?: string }) {
  const at = clampStep(step, count);
  if (count <= 1) return null;
  return (
    <ButtonRow>
      {at > 0 ? <Button title="Back" variant="secondary" onPress={() => onStep(at - 1)} /> : <View />}
      {at < count - 1 ? <Button title={nextLabel ?? 'Next'} onPress={() => onStep(at + 1)} /> : <View />}
    </ButtonRow>
  );
}

const styles = StyleSheet.create({
  label: { fontSize: 14, fontWeight: '700', color: colors.text },
  row: { flexDirection: 'row', gap: 4 },
  segment: { flex: 1, height: 6, borderRadius: 3, backgroundColor: colors.border },
  segmentDone: { backgroundColor: colors.primary },
});
