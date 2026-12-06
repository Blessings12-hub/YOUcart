import { useRouter } from 'expo-router';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { authRoute, type AuthMethod, type AuthMode } from '../domain/authRoute';
import { useFlags } from '../features/switches/useFlags';
import { colors, radius, spacing } from '../theme';

// The top of every sign-in screen: first how you want to use YOUcart (email or phone number), then whether you are
// signing in or creating an account. Phone is hidden until the owner switches phone accounts on.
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
      {showPhone ? (
        <Segment
          options={[{ key: 'email', label: 'Email' }, { key: 'phone', label: 'Phone number' }]}
          value={method}
          onPick={(k) => go(k as AuthMethod, mode)}
        />
      ) : null}
      <Segment
        options={[{ key: 'in', label: 'Sign in' }, { key: 'up', label: 'Create account' }]}
        value={mode}
        onPick={(k) => go(method, k as AuthMode)}
      />
    </View>
  );
}

function Segment({ options, value, onPick }: { options: { key: string; label: string }[]; value: string; onPick: (key: string) => void }) {
  return (
    <View style={styles.segment}>
      {options.map((o) => {
        const on = o.key === value;
        return (
          <Pressable key={o.key} accessibilityRole="button" accessibilityState={{ selected: on }} onPress={() => onPick(o.key)} style={[styles.item, on && styles.itemOn]}>
            <Text style={[styles.text, on && styles.textOn]}>{o.label}</Text>
          </Pressable>
        );
      })}
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { gap: spacing.sm },
  segment: { flexDirection: 'row', backgroundColor: colors.primarySoft, borderRadius: radius.md, padding: 4, gap: 4 },
  item: { flex: 1, paddingVertical: 10, borderRadius: radius.sm, alignItems: 'center' },
  itemOn: { backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  text: { color: colors.muted, fontWeight: '600' },
  textOn: { color: colors.primary, fontWeight: '800' },
});
