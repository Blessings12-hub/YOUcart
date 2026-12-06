import Ionicons from '@expo/vector-icons/Ionicons';
import { useRouter } from 'expo-router';
import { Pressable, StyleSheet, Text } from 'react-native';

import { colors } from '../theme';

// A back button for screens that can be opened with nothing behind them (a link, a refresh, a screen opened by replace).
// If there is a screen to go back to it goes there; otherwise it goes to `fallback`.
export function HeaderBack({ fallback = '/' }: { fallback?: string }) {
  const router = useRouter();
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel="Go back"
      hitSlop={10}
      onPress={() => (router.canGoBack() ? router.back() : router.replace(fallback as never))}
      style={styles.btn}
    >
      <Ionicons name="chevron-back" size={26} color={colors.text} />
      <Text style={styles.text}>Back</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  btn: { flexDirection: 'row', alignItems: 'center', paddingRight: 8, marginLeft: 4 },
  text: { fontSize: 16, color: colors.text },
});
