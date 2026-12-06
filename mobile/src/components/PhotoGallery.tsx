import Ionicons from '@expo/vector-icons/Ionicons';
import { useState } from 'react';
import { Pressable, ScrollView, StyleSheet, Text, useWindowDimensions, View } from 'react-native';

import { listingImageUrl } from '../lib/supabase';
import { colors, spacing } from '../theme';
import { PhotoViewer } from './PhotoViewer';
import { RetryImage } from './RetryImage';

// Swipeable photos. Every photo is shown whole (never cropped) on a soft background, with a "2 / 5" counter and dots.
export function PhotoGallery({ paths }: { paths: string[] }) {
  const { width: screen } = useWindowDimensions();
  const width = Math.min(screen, 720);
  const height = Math.round(width * 1.0);
  const [index, setIndex] = useState(0);
  const [open, setOpen] = useState(false);

  if (paths.length === 0) {
    return (
      <View style={[styles.frame, { width, height: Math.round(height * 0.6) }]}>
        <Ionicons name="image-outline" size={40} color={colors.muted} accessibilityElementsHidden />
        <Text style={styles.none}>No photo</Text>
      </View>
    );
  }
  return (
    <View style={{ width, alignSelf: 'center' }}>
      <ScrollView
        horizontal
        pagingEnabled
        showsHorizontalScrollIndicator={false}
        onMomentumScrollEnd={(e) => setIndex(Math.round(e.nativeEvent.contentOffset.x / width))}
        scrollEventThrottle={64}
      >
        {paths.map((path, i) => (
          <Pressable key={path} accessibilityRole="button" accessibilityLabel={`Open photo ${i + 1} full screen`} onPress={() => { setIndex(i); setOpen(true); }} style={[styles.frame, { width, height }]}>
            <RetryImage source={{ uri: listingImageUrl(path) }} style={{ width, height }} resizeMode="contain" accessibilityLabel={`Photo ${i + 1} of ${paths.length}`} />
          </Pressable>
        ))}
      </ScrollView>
      <PhotoViewer paths={paths} start={index} visible={open} onClose={() => setOpen(false)} />
      {paths.length > 1 ? (
        <>
          <View style={styles.counter}><Text style={styles.counterText}>{index + 1} / {paths.length}</Text></View>
          <View style={styles.dots} accessibilityElementsHidden>
            {paths.map((p, i) => <View key={p} style={[styles.dot, i === index && styles.dotOn]} />)}
          </View>
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  frame: { backgroundColor: '#F6F0E7', alignItems: 'center', justifyContent: 'center', gap: spacing.xs },
  none: { fontSize: 13, color: colors.muted },
  counter: { position: 'absolute', top: spacing.md, right: spacing.md, backgroundColor: 'rgba(0,0,0,0.55)', borderRadius: 999, paddingHorizontal: 10, paddingVertical: 4 },
  counterText: { color: '#fff', fontSize: 12, fontWeight: '700' },
  dots: { flexDirection: 'row', justifyContent: 'center', gap: 6, paddingVertical: spacing.sm, backgroundColor: colors.background },
  dot: { width: 7, height: 7, borderRadius: 4, backgroundColor: colors.border },
  dotOn: { backgroundColor: colors.primary, width: 18 },
});
