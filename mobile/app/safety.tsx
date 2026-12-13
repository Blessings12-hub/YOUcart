import { Fragment } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';

import { useRouter } from 'expo-router';
import { Button, Notice, SectionTitle } from '../src/components/ui';
import { SAFETY_SECTIONS } from '../src/domain/safetyTips';
import { colors, spacing } from '../src/theme';

// Open to everyone, including guests, so it can be shared and read before signing up.
export default function Safety() {
  const router = useRouter();
  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <Notice>At the moment YOUcart does not hold your money. You and the seller agree how to pay, so a few habits keep you safe.</Notice>
      {SAFETY_SECTIONS.map((s) => (
        <Fragment key={s.title}>
          <SectionTitle>{s.title}</SectionTitle>
          {s.points.map((p) => (
            <Text key={p} style={styles.text}>{'•  '}{p}</Text>
          ))}
        </Fragment>
      ))}
      <Button title="Speed report (for the YOUcart team)" variant="secondary" onPress={() => router.push('/speed')} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  text: { fontSize: 15, color: colors.text, lineHeight: 22 },
});
