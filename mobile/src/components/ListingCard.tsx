import Ionicons from '@expo/vector-icons/Ionicons';
import { useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../auth/AuthProvider';
import { conditionLabel } from '../domain/listing';
import { formatKwacha } from '../domain/money';
import { toggle as toggleCompare, useCompare } from '../features/comparison/store';
import { loadFavourites, toggleFavourite, useFavouriteIds } from '../features/listings/favouritesStore';
import type { ListingSummary } from '../features/listings/types';
import { useDataSaver } from '../lib/dataSaver';
import { showAlert } from '../lib/dialog';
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
  const favourites = useFavouriteIds();
  const compareIds = useCompare();
  const saved = favourites.has(listing.id);
  const inCompare = compareIds.includes(listing.id);
  useEffect(() => { if (!compact) void loadFavourites(userId ?? null); }, [userId, compact]);

  function onHeart() {
    if (!userId) {
      showAlert('Sign in to save items', 'Create a free account or sign in to keep a list of items you like.', [
        { text: 'Not now', style: 'cancel' },
        { text: 'Sign in', onPress: () => router.push('/sign-in') },
      ]);
      return;
    }
    toggleFavourite(listing.id).catch((e: Error) => showAlert('Not saved', e.message));
  }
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
        <View style={styles.pills} pointerEvents="none">
          {listing.promoted ? (
            <View style={[styles.pill, styles.pillDark]}>
              <Ionicons name="sparkles-outline" size={12} color="#E8731A" accessibilityElementsHidden />
              <Text style={[styles.pillText, { color: '#FFFFFF' }]}>Promoted</Text>
            </View>
          ) : null}
          <View style={styles.pill}>
            <Text style={styles.pillText}>{conditionLabel(listing.condition)}</Text>
          </View>
        </View>
        {!compact ? (
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={saved ? 'Remove from saved' : 'Save this item'}
            hitSlop={6}
            onPress={onHeart}
            style={styles.heart}
          >
            <Ionicons name={saved ? 'heart' : 'heart-outline'} size={20} color={saved ? colors.primary : colors.text} />
          </Pressable>
        ) : null}
      </View>
      <View style={[styles.body, compact && { padding: spacing.sm }]}>
        <View style={styles.priceRow}>
          <Text style={[styles.price, compact && { fontSize: 15 }]}>{formatKwacha(listing.price)}</Text>
          {listing.delivery ? (
            <View style={styles.tag}>
              <Ionicons name="bus-outline" size={13} color={colors.primary} accessibilityElementsHidden />
              <Text style={styles.tagText}>{listing.delivery === 'free' ? 'Free delivery' : 'Delivery'}</Text>
            </View>
          ) : null}
        </View>
        <Text style={styles.title} numberOfLines={compact ? 1 : 2}>{listing.title}</Text>
        <View style={[styles.where, !compact && styles.whereLine]}>
          <Ionicons name="location-outline" size={13} color={colors.primary} accessibilityElementsHidden />
          <Text style={styles.meta} numberOfLines={1}>{listing.area}</Text>
        </View>
        {!compact ? (
          <View style={styles.sellerRow}>
            <View style={styles.sellerName}>
              <Text style={styles.seller} numberOfLines={1}>{listing.sellerName}</Text>
              {listing.sellerLevel !== 'unverified' ? (
                <Ionicons name="checkmark-circle-outline" size={16} color={colors.primary} accessibilityLabel={listing.sellerLevel === 'identity_verified' ? 'ID verified seller' : 'Verified seller'} />
              ) : null}
            </View>
            <Pressable
              accessibilityRole="button"
              accessibilityLabel={inCompare ? 'Remove from compare' : 'Add to compare'}
              hitSlop={6}
              onPress={() => { if (toggleCompare(listing.id)) showAlert('Compare list is full', 'You can compare up to 4 items. Remove one first.'); }}
              style={[styles.compare, inCompare && styles.compareOn]}
            >
              <Ionicons name={inCompare ? 'checkmark' : 'git-compare-outline'} size={14} color={inCompare ? '#FFFFFF' : colors.muted} />
              {width >= 250 ? <Text style={[styles.compareText, inCompare && { color: '#FFFFFF' }]}>{inCompare ? 'Added' : 'Compare'}</Text> : null}
            </Pressable>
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
  priceRow: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: spacing.xs },
  tag: { flexDirection: 'row', alignItems: 'center', gap: 3 },
  tagText: { fontSize: 12, fontWeight: '600', color: colors.primary },
  where: { flexDirection: 'row', alignItems: 'center', gap: 3 },
  whereLine: { paddingBottom: spacing.xs, borderBottomWidth: 1, borderBottomColor: '#F4E9DB' },
  sellerRow: { flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: spacing.xs, marginTop: spacing.xs },
  sellerName: { flex: 1, minWidth: 0, flexDirection: 'row', alignItems: 'center', gap: 4 },
  seller: { flexShrink: 1, fontSize: 13, fontWeight: '700', color: colors.text },
  compare: { flexShrink: 0, flexDirection: 'row', alignItems: 'center', justifyContent: 'center', gap: 4, minWidth: 30, minHeight: 30, borderRadius: 999, borderWidth: 1, borderColor: colors.border, backgroundColor: '#FFF6EA', paddingHorizontal: 8, paddingVertical: 5 },
  compareOn: { backgroundColor: colors.primary, borderColor: colors.primary },
  compareText: { fontSize: 12, fontWeight: '600', color: colors.muted },
  pills: { position: 'absolute', left: 8, top: 8, flexDirection: 'row', gap: 6 },
  pill: { flexDirection: 'row', alignItems: 'center', gap: 4, borderRadius: 999, backgroundColor: 'rgba(255,255,255,0.95)', paddingHorizontal: 10, paddingVertical: 4 },
  pillDark: { backgroundColor: '#2A1D14' },
  pillText: { fontSize: 11, fontWeight: '700', color: colors.text },
  heart: { position: 'absolute', right: 8, top: 8, width: 36, height: 36, borderRadius: 18, backgroundColor: 'rgba(255,255,255,0.95)', alignItems: 'center', justifyContent: 'center' },
  bar: { height: 12, borderRadius: 6, backgroundColor: colors.border },
});
