import { ScrollView, StyleSheet, Switch, Text, View } from 'react-native';

import { useRouter } from 'expo-router';

import { Button, SectionTitle } from '../../src/components/ui';
import { setDataSaver, useDataSaver } from '../../src/lib/dataSaver';
import { colors, spacing } from '../../src/theme';

export default function AppSettings() {
  const saver = useDataSaver();
  const router = useRouter();
  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
      <SectionTitle>Mobile data</SectionTitle>
      <View style={styles.row}>
        <View style={{ flex: 1, gap: 4 }}>
          <Text style={styles.label}>Data saver</Text>
          <Text style={styles.help}>
            Lists show a plain card and load a photo only when you tap Show photo. A listing opens with its first photo, and you load the rest when you want them. Good for slow or expensive mobile data.
          </Text>
        </View>
        <Switch accessibilityLabel="Data saver" value={saver} onValueChange={(v) => void setDataSaver(v)} />
      </View>
      <Text style={styles.help}>This setting is kept on this phone only.</Text>
      <SectionTitle>Delivery work</SectionTitle>
      <Text style={styles.help}>For delivery drivers, delivery companies and YOUcart's delivery team. These only work once YOUcart has switched the delivery department on.</Text>
      <Button title="I am a driver" variant="secondary" onPress={() => router.push('/driver')} />
      <Button title="My delivery company" variant="secondary" onPress={() => router.push('/delivery-company')} />
      <Button title="Delivery administration" variant="secondary" onPress={() => router.push('/delivery-admin')} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.md },
  label: { fontSize: 16, fontWeight: '600', color: colors.text },
  help: { fontSize: 13, color: colors.muted, lineHeight: 19 },
});
