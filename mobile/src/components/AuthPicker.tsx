import { useRouter } from 'expo-router';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { authRoute, type AuthMethod, type AuthMode } from '../domain/authRoute';
import { useFlags } from '../features/switches/useFlags';
import { colors, radius, spacing } from '../theme';

// Two choices at the top of every sign-in screen. Big tabs: sign in or create an account. Under them, small pills:
// use email or use a phone number. Phone is hidden until the owner switches phone accounts on.
export function AuthPicker({ method, mode }: { method: AuthMethod; mode: AuthMode }) {
  const router = useRouter();
  const flags = useFlags();
  const go = (m: AuthMethod, d: AuthMode) => {
    if (m === method && d === mode) return;
    router.replace(authRoute(m, d));
  };
  const showPhone = !!flags['auth.phone.enabled'];

  return (
    <View style={styles.wrap}>
      <View style={styles.tabs} accessibilityRole="tablist">
        {([['in', 'Sign in'], ['up', 'Create account']] as const).map(([key, label]) => {
          const on = key === mode;
          return (
            <Pressable key={key} accessibilityRole="tab" accessibilityState={{ selected: on }} onPress={() => go(method, key)} style={styles.tab}>
              <Text style={[styles.tabText, on && styles.tabTextOn]}>{label}</Text>
              <View style={[styles.bar, on && styles.barOn]} />
            </Pressable>
          );
        })}
      </View>
      {showPhone ? (
        <View style={styles.pills}>
          {([['email', 'Email'], ['phone', 'Phone number']] as const).map(([key, label]) => {
            const on = key === method;
            return (
              <Pressable key={key} accessibilityRole="button" accessibilityState={{ selected: on }} onPress={() => go(key, mode)} style={[styles.pill, on && styles.pillOn]}>
                <Text style={[styles.pillText, on && styles.pillTextOn]}>{label}</Text>
              </Pressable>
            );
          })}
        </View>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { gap: spacing.lg },
  tabs: { flexDirection: 'row', borderBottomWidth: 1, borderBottomColor: colors.border },
  tab: { flex: 1, alignItems: 'center', paddingTop: spacing.md },
  tabText: { fontSize: 16, fontWeight: '600', color: colors.muted, paddingBottom: spacing.md },
  tabTextOn: { color: colors.text, fontWeight: '800' },
  bar: { height: 3, alignSelf: 'stretch', backgroundColor: 'transparent', borderTopLeftRadius: 3, borderTopRightRadius: 3 },
  barOn: { backgroundColor: colors.primary },
  pills: { flexDirection: 'row', gap: spacing.sm },
  pill: { paddingVertical: 8, paddingHorizontal: 16, borderRadius: 999, borderWidth: 1, borderColor: colors.border, backgroundColor: colors.surface },
  pillOn: { backgroundColor: colors.primarySoft, borderColor: colors.primary },
  pillText: { fontSize: 14, fontWeight: '600', color: colors.muted },
  pillTextOn: { color: colors.primaryDark, fontWeight: '800' },
});
