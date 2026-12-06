import Ionicons from '@expo/vector-icons/Ionicons';
import { useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { AppState, Pressable, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { badgeText } from '../domain/unread';
import { countUnreadNotifications, watchNotifications } from '../features/notifications/api';
import { colors } from '../theme';

// A bell with the number of unread notifications. Opens the Notifications screen.
// The count is only a convenience: if it cannot be loaded the bell still works, just without a number.
export function NotificationBell() {
  const router = useRouter();
  const { userId } = useAuth();
  const [count, setCount] = useState(0);

  useEffect(() => {
    if (!userId) { setCount(0); return undefined; }
    let alive = true;
    const refresh = () => { void countUnreadNotifications().then((n) => { if (alive) setCount(n); }).catch(() => undefined); };
    refresh();
    const stop = watchNotifications(userId, refresh);
    const timer = setInterval(refresh, 60_000);
    const sub = AppState.addEventListener('change', (s) => { if (s === 'active') refresh(); });
    return () => { alive = false; stop(); clearInterval(timer); sub.remove(); };
  }, [userId]);

  if (!userId) return null;
  const text = badgeText(count);
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={count > 0 ? `Notifications, ${count} unread` : 'Notifications'}
      onPress={() => router.push('/notifications')}
      hitSlop={8}
      style={styles.wrap}
    >
      <Ionicons name="notifications-outline" size={26} color={colors.text} />
      {text ? <View style={styles.badge}><Text style={styles.badgeText}>{text}</Text></View> : null}
    </Pressable>
  );
}

const styles = StyleSheet.create({
  wrap: { marginRight: 14, padding: 2 },
  badge: { position: 'absolute', top: -3, right: -5, minWidth: 18, height: 18, paddingHorizontal: 4, borderRadius: 9, backgroundColor: colors.danger, alignItems: 'center', justifyContent: 'center' },
  badgeText: { color: colors.onPrimary, fontSize: 11, fontWeight: '800' },
});
