import { Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useState } from 'react';

import { formatKwacha } from '../domain/money';
import { friendlyError } from '../lib/errors';
import { listingImageUrl } from '../lib/supabase';
import { colors, radius, spacing } from '../theme';
import { PhotoViewer } from './PhotoViewer';
import { RetryImage } from './RetryImage';
import { Button, Field, Notice } from './ui';

// One row in a "second look" list: photos, facts, a note and two buttons. Used by second reviews and weekly audits.
export function DecisionRow({
  title, price, seller, photos, lines, yesLabel, noLabel, noteRequiredFor, onDecide,
}: {
  title: string; price: number; seller: string; photos: string[]; lines: string[]; yesLabel: string; noLabel: string;
  noteRequiredFor: 'both' | 'no'; onDecide: (yes: boolean, note: string) => Promise<void>;
}) {
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [viewer, setViewer] = useState<number | null>(null);

  async function go(yes: boolean) {
    const needs = noteRequiredFor === 'both' || !yes;
    if (needs && note.trim().length < 5) { setError('Write a short note (at least 5 letters) first.'); return; }
    setBusy(true); setError('');
    try { await onDecide(yes, note); } catch (e) { setError(friendlyError(e)); setBusy(false); }
  }

  return (
    <View style={styles.card}>
      {photos.length > 0 ? (
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: spacing.sm }}>
          {photos.map((path, i) => (
            <Pressable key={path} onPress={() => setViewer(i)} accessibilityRole="button" accessibilityLabel={`Open photo ${i + 1} full screen`}>
              <RetryImage source={{ uri: listingImageUrl(path) }} style={styles.photo} resizeMode="cover" />
            </Pressable>
          ))}
        </ScrollView>
      ) : null}
      <PhotoViewer paths={photos} start={viewer ?? 0} visible={viewer !== null} onClose={() => setViewer(null)} />
      <Text style={styles.title}>{title}</Text>
      <Text style={styles.price}>{formatKwacha(price)} · {seller}</Text>
      {lines.map((l, i) => <Text key={i} style={styles.meta}>{l}</Text>)}
      <Field label={noteRequiredFor === 'both' ? 'Your note (required)' : 'Note (required if you disagree)'} value={note} onChangeText={setNote} maxLength={300} multiline />
      {error ? <Notice tone="error">{error}</Notice> : null}
      <Button title={yesLabel} onPress={() => go(true)} loading={busy} />
      <Button title={noLabel} variant="secondary" onPress={() => go(false)} disabled={busy} />
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.lg, gap: spacing.sm },
  photo: { width: 140, height: 140, borderRadius: radius.sm, backgroundColor: colors.primarySoft },
  title: { fontSize: 17, fontWeight: '600', color: colors.text },
  price: { fontSize: 15, fontWeight: '700', color: colors.text },
  meta: { fontSize: 13, color: colors.muted },
});
