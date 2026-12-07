import { useEffect, useState, type ReactNode } from 'react';
import { ActivityIndicator, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { TEST_LABEL, addressProblem, databaseProblem } from '../domain/appEnv';
import { appEnv, supabase, supabaseUrl } from '../lib/supabase';
import { colors } from '../theme';

// Keeps test and live apart. Two checks (see domain/appEnv.ts):
//   1. from the address the app was built with, before anything is shown or asked;
//   2. from what the database says it is. A TEST copy waits for this answer before showing anything.
//      A LIVE copy does not wait, so real people are never slowed down.
// A TEST copy also wears a small label so nobody mistakes it for the real app.
export function EnvironmentGuard({ children }: { children: ReactNode }) {
  const fromAddress = addressProblem(appEnv, supabaseUrl);
  const insets = useSafeAreaInsets();
  const [fromDatabase, setFromDatabase] = useState<string | null>(null);
  const [checked, setChecked] = useState(appEnv !== 'test' || !!fromAddress);

  useEffect(() => {
    if (fromAddress) return;
    let alive = true;
    // 4 seconds is the longest a TEST copy waits. A slow or older database never locks anyone out.
    const stop = setTimeout(() => { if (alive) setChecked(true); }, 4000);
    void (async () => {
      try {
        const { data } = await supabase.rpc('app_environment');
        if (alive) setFromDatabase(databaseProblem(appEnv, data));
      } catch {
        // An older database without the function, or no signal: never lock anyone out because of this.
      } finally {
        if (alive) setChecked(true);
      }
    })();
    return () => { alive = false; clearTimeout(stop); };
  }, [fromAddress]);

  const problem = fromAddress ?? fromDatabase;
  if (problem) {
    return (
      <View style={styles.center}>
        <Text style={styles.title}>Stopped to protect your data</Text>
        <Text style={styles.text}>{problem}</Text>
        <Text style={styles.text}>Tell the person who built this copy. Nothing was changed.</Text>
      </View>
    );
  }
  if (!checked) return <View style={styles.center}><ActivityIndicator color={colors.primary} /></View>;
  return (
    <>
      {children}
      {appEnv === 'test' ? (
        <View pointerEvents="none" style={[styles.pill, { top: insets.top }]} accessibilityLabel="This is the test version">
          <Text style={styles.pillText}>{TEST_LABEL}</Text>
        </View>
      ) : null}
    </>
  );
}

const styles = StyleSheet.create({
  center: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: 24, gap: 12, backgroundColor: colors.background },
  title: { fontSize: 20, fontWeight: '700', color: colors.text, textAlign: 'center' },
  text: { fontSize: 15, color: colors.muted, textAlign: 'center', lineHeight: 22 },
  // Sits at the very top edge, centred, so it never covers a button, a tab or the text being read.
  pill: { position: 'absolute', alignSelf: 'center', opacity: 0.9, backgroundColor: '#B3261E', paddingHorizontal: 10, paddingVertical: 0, borderBottomLeftRadius: 8, borderBottomRightRadius: 8 },
  pillText: { color: '#FFFFFF', fontSize: 10, fontWeight: '700' },
});
