import Ionicons from '@expo/vector-icons/Ionicons';
import { useEffect, useRef, useState } from 'react';
import { Modal, Platform, Pressable, ScrollView, StyleSheet, Text, useWindowDimensions, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { listingImageUrl } from '../lib/supabase';
import { RetryImage } from './RetryImage';

// Full-screen photos: the whole picture at the biggest clear size, swipe sideways for the next one,
// pinch to zoom (iPhone). "3 / 8" shows where you are. Tap the cross (or the back gesture) to close.
export function PhotoViewer({ paths, start, visible, onClose }: { paths: string[]; start: number; visible: boolean; onClose: () => void }) {
  const { width, height } = useWindowDimensions();
  const insets = useSafeAreaInsets();
  const [index, setIndex] = useState(start);
  const scroller = useRef<ScrollView>(null);

  useEffect(() => {
    if (!visible) return;
    setIndex(start);
    // Wait a moment so the list exists before jumping to the tapped photo.
    const t = setTimeout(() => scroller.current?.scrollTo({ x: start * width, animated: false }), 30);
    return () => clearTimeout(t);
  }, [visible, start, width]);

  return (
    <Modal visible={visible} transparent={false} animationType="fade" onRequestClose={onClose} statusBarTranslucent>
      <View style={styles.screen}>
        <ScrollView
          ref={scroller}
          horizontal
          pagingEnabled
          showsHorizontalScrollIndicator={false}
          onMomentumScrollEnd={(e) => setIndex(Math.round(e.nativeEvent.contentOffset.x / width))}
          scrollEventThrottle={64}
          contentOffset={{ x: start * width, y: 0 }}
        >
          {paths.map((path, i) => (
            <ScrollView
              key={path}
              style={{ width, height }}
              contentContainerStyle={{ width, height, alignItems: 'center', justifyContent: 'center' }}
              maximumZoomScale={Platform.OS === 'ios' ? 4 : 1}
              minimumZoomScale={1}
              bouncesZoom
              showsHorizontalScrollIndicator={false}
              showsVerticalScrollIndicator={false}
            >
              <RetryImage source={{ uri: listingImageUrl(path) }} style={{ width, height: height * 0.8 }} resizeMode="contain" accessibilityLabel={`Photo ${i + 1} of ${paths.length}`} />
            </ScrollView>
          ))}
        </ScrollView>
        <Pressable accessibilityRole="button" accessibilityLabel="Close photos" onPress={onClose} hitSlop={12} style={[styles.close, { top: insets.top + 8 }]}>
          <Ionicons name="close" size={26} color="#fff" />
        </Pressable>
        {paths.length > 1 ? (
          <View style={[styles.counter, { top: insets.top + 12 }]}><Text style={styles.counterText}>{index + 1} / {paths.length}</Text></View>
        ) : null}
      </View>
    </Modal>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: '#000' },
  close: { position: 'absolute', left: 12, width: 40, height: 40, borderRadius: 20, backgroundColor: 'rgba(255,255,255,0.18)', alignItems: 'center', justifyContent: 'center' },
  counter: { position: 'absolute', right: 14, backgroundColor: 'rgba(255,255,255,0.18)', borderRadius: 999, paddingHorizontal: 12, paddingVertical: 5 },
  counterText: { color: '#fff', fontSize: 13, fontWeight: '700' },
});
