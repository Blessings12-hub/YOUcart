import { useCallback, useEffect, useState } from 'react';
import { Linking, StyleSheet, Text, View } from 'react-native';

import { Button } from '../../components/ui';
import { etaText, mapsLink, secondsAgoText, type TrackView } from '../../domain/switches';
import { colors, radius, spacing } from '../../theme';
import { fetchTrackView } from '../switches/api';

// Live tracking for the buyer. Shows nothing at all while the feature is switched off (the server says so).
// It refreshes every 15 seconds while open. "Open in Maps" hands the point to the phone's own maps app.
export function TrackingCard({ orderId }: { orderId: string }) {
  const [view, setView] = useState<TrackView>({ enabled: false });
  const [tick, setTick] = useState(Date.now());

  const load = useCallback(async () => {
    setView(await fetchTrackView(orderId));
    setTick(Date.now());
  }, [orderId]);

  useEffect(() => {
    void load();
    const timer = setInterval(() => { void load(); }, 15_000);
    return () => clearInterval(timer);
  }, [load]);

  if (!view.enabled || !view.active) return null;
  const eta = etaText(view.eta, view.etaSource, tick);

  return (
    <View style={styles.card}>
      <Text style={styles.title}>Live tracking</Text>
      {view.last ? (
        <>
          <Text style={styles.line}>Last location {secondsAgoText(view.last.at, tick)}{view.stale ? ' (the signal may be weak)' : ''}</Text>
          <Button title="Open in Maps" variant="secondary" onPress={() => { void Linking.openURL(mapsLink(view.last!.lat, view.last!.lng)); }} />
        </>
      ) : (
        <Text style={styles.line}>The rider has not shared a location yet.</Text>
      )}
      {eta ? <Text style={styles.line}>{eta}</Text> : null}
      <Text style={styles.small}>A location is only an indication. Use the PIN steps above to confirm hand-over.</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  line: { fontSize: 14, color: colors.text },
  small: { fontSize: 12, color: colors.muted },
});
