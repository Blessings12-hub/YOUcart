import * as SplashScreen from 'expo-splash-screen';
import { useEffect, useRef, useState } from 'react';
import { Animated, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { SPLASH_TAGLINE, splashFinished } from '../domain/splash';
import { colors } from '../theme';
import { Logo } from './Logo';

// Shown once each time the app is opened: the logo and name in the middle, "Buy. Sell. Deliver." at the bottom.
// It sits on top of the app while the app gets ready, then fades away.
let alreadyShown = false;

export function SplashOverlay() {
  const { loading } = useAuth();
  const [visible, setVisible] = useState(!alreadyShown);
  const [elapsed, setElapsed] = useState(0);
  const fade = useRef(new Animated.Value(1)).current;

  useEffect(() => {
    if (!visible) return;
    const start = Date.now();
    const timer = setInterval(() => setElapsed(Date.now() - start), 200);
    return () => clearInterval(timer);
  }, [visible]);

  const finished = visible && splashFinished(elapsed, !loading);

  useEffect(() => {
    if (!finished) return;
    alreadyShown = true;
    Animated.timing(fade, { toValue: 0, duration: 400, useNativeDriver: true }).start(() => setVisible(false));
  }, [finished, fade]);

  // If the opening screen was already shown (or fails), never leave the phone's cream screen stuck on top.
  useEffect(() => {
    if (!visible) SplashScreen.hideAsync().catch(() => {});
  }, [visible]);

  if (!visible) return null;
  return (
    <Animated.View
      style={[styles.fill, { opacity: fade }]}
      pointerEvents="auto"
      onLayout={() => { SplashScreen.hideAsync().catch(() => {}); }} accessibilityLabel="YOUcart. Buy. Sell. Deliver.">
      <View style={styles.center}>
        <Logo size={96} stacked />
      </View>
      <View style={styles.bottom}>
        {SPLASH_TAGLINE.map((word, i) => (
          <Text key={word} style={[styles.word, i === 1 ? { color: colors.accent } : null]}>{word}</Text>
        ))}
      </View>
    </Animated.View>
  );
}


const styles = StyleSheet.create({
  fill: { ...StyleSheet.absoluteFillObject, backgroundColor: colors.background, zIndex: 1000, justifyContent: 'center' },
  center: { alignItems: 'center', justifyContent: 'center' },
  bottom: { position: 'absolute', left: 0, right: 0, bottom: 56, flexDirection: 'row', justifyContent: 'center', gap: 14 },
  word: { fontSize: 18, fontWeight: '800', color: colors.ink, letterSpacing: 0.5 },
});
