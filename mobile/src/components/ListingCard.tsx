import Ionicons from '@expo/vector-icons/Ionicons';
import { useRouter } from 'expo-router';
import { useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { conditionLabel } from '../domain/listing';
import { formatKwacha } from '../domain/money';
import type { ListingSummary } from '../features/listings/types';
import { useDataSaver } from '../lib/dataSaver';
import { listingImageUrl, listingThumbUrl } from '../lib/supabase';
import { colors, radius, spacing } from '../theme';
import { RetryImage } from './RetryImage';

// A listing tile: a large photo, the price first, then the title. The whole photo is always shown (never cropped).
// The width is given in pixels by the screen (see useGrid), so tiles keep their shape in every list.
export function ListingCard({ listing, width, compact = false }: { listing: ListingSummary; width: number; compact?: boolean }) {
  const router = useRouter();
  const { userId } = useAuth();
  const saver = useDataSaver();
  const [shown, setShown] = useState(false);
  const hidePhoto = saver && !shown && !!listing.imagePath;
  const frame = { width, height: Math.round(width * (compact ? 0.85 : 1.15)) };

  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`${listing.title}, ${formatKwacha(listing.price)}`}
      style={({ pressed }) => [styles.card, { width }, pressed && { opacity: 0.92 }]}
      // A seller's own item opens in their selling tools, not the buyer view.
      onPress={() => router.push(userId && listing.sellerId === userId ? `/selling/listing/${listing.id}` : `/listing/${listing.id}`)}
    >
      <View style={[styles.frame, frame]}>
        {hidePhoto ? (
          <Pressable accessibilityRole="button" accessibilityLabel="Show photo" onPress={() => setShown(true)} style={styles.center}>
            <Text style={styles.showText}>Show photo</Text>
          </Pressable>
        ) : listing.imagePath ? (
          <RetryImage source={{ uri: listingThumbUrl(listing.imagePath) }} fallbackUri={listingImageUrl(listing.imagePath)} style={frame} resizeMode="contain" accessibilityLabel={listing.title} />
        ) : (
          <View style={styles.center}>
            <Ionicons name="image-outline" size={32} color={colors.muted} accessibilityElementsHidden />
            <Text style={styles.noPhoto}>No photo</Text>
          </View>
        )}
        <View style={styles.pill} pointerEvents="none">
          <Text style={styles.pillText}>{conditionLabel(listing.condition)}</Text>
        </View>
      </View>
      <View style={[styles.body, compact && { padding: spacing.sm }]}>
        <Text style={[styles.price, compact && { fontSize: 15 }]}>{formatKwacha(listing.price)}</Text>
        <Text style={styles.title} numberOfLines={compact ? 1 : 2}>{listing.title}</Text>
        <View style={styles.where}>
          <Ionicons name="location-outline" size={13} color={colors.primary} accessibilityElementsHidden />
          <Text style={styles.meta} numberOfLines={1}>{listing.area}</Text>
        </View>
        {!compact && listing.sellerName ? (
          <View style={styles.sellerRow}>
            <Text style={styles.seller} numberOfLines={1}>{listing.sellerName}</Text>
            {listing.sellerLevel !== 'unverified' ? (
              <Ionicons name="checkmark-circle" size={15} color={colors.primary} accessibilityLabel={listing.sellerLevel === 'identity_verified' ? 'ID verified seller' : 'Verified seller'} />
            ) : null}
          </View>
        ) : null}
      </View>
    </Pressable>
  );
}

// Grey placeholder tiles shown while the first listings load, so the page never looks empty or broken.
export function ListingCardSkeleton({ width }: { width: number }) {
  return (
    <View style={[styles.card, { width }]}>
      <View style={[styles.frame, { width, height: Math.round(width * 1.15) }]} />
      <View style={styles.body}>
        <View style={[styles.bar, { width: '45%', height: 16 }]} />
        <View style={[styles.bar, { width: '90%' }]} />
        <View style={[styles.bar, { width: '60%' }]} />
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, overflow: 'hidden' },
  frame: { backgroundColor: '#F6F0E7', alignItems: 'center', justifyContent: 'center', overflow: 'hidden' },
  center: { alignItems: 'center', justifyContent: 'center', gap: spacing.xs, flex: 1, alignSelf: 'stretch' },
  showText: { fontSize: 13, fontWeight: '600', color: colors.primary },
  noPhoto: { fontSize: 12, color: colors.muted },
  body: { padding: spacing.md, gap: 3 },
  price: { fontSize: 18, fontWeight: '800', color: colors.primaryDark },
  title: { fontSize: 14, lineHeight: 19, color: colors.text, minHeight: 38 },
  meta: { flexShrink: 1, fontSize: 12, color: colors.muted },
  where: { flexDirection: 'row', alignItems: 'center', gap: 3 },
  sellerRow: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: spacing.xs, marginTop: spacing.xs, paddingTop: spacing.xs, borderTopWidth: 1, borderTopColor: '#F4E9DB' },
  seller: { flexShrink: 1, fontSize: 12, fontWeight: '600', color: colors.text },
  pill: { position: 'absolute', left: 8, top: 8, borderRadius: 999, backgroundColor: 'rgba(255,255,255,0.95)', paddingHorizontal: 9, paddingVertical: 3 },
  pillText: { fontSize: 11, fontWeight: '600', color: colors.text },
  bar: { height: 12, borderRadius: 6, backgroundColor: colors.border },
});
