import { useState } from 'react';
import { Linking, StyleSheet, Text, View } from 'react-native';

import { friendlyError } from '../lib/errors';
import { colors, radius, spacing } from '../theme';
import { Button } from './ui';

// One uploaded document in a staff review screen (seller and business). Each card keeps its OWN "working" state, so pressing
// Accept on one document no longer greys out or reacts on all the others.
// Accept is only possible after the file has been opened once: opening runs the safety check and writes the audit entry.
export function DocumentReviewCard({
  title, scan, review, canReview, note, openDocument, reviewDocument, onDone, onError,
}: {
  title: string;
  scan: string;
  review: string;
  canReview: boolean;
  note: string;
  openDocument: () => Promise<string>;
  reviewDocument: (accept: boolean) => Promise<unknown>;
  onDone: (message: string) => Promise<void> | void;
  onError: (message: string) => void;
}) {
  const [working, setWorking] = useState<'open' | 'accept' | 'reject' | null>(null);

  async function run(kind: 'open' | 'accept' | 'reject') {
    if (working) return; // never twice at once on this document
    setWorking(kind);
    try {
      if (kind === 'open') {
        const url = await openDocument();
        await onDone('');
        await Linking.openURL(url);
      } else {
        await reviewDocument(kind === 'accept');
        await onDone(kind === 'accept' ? 'Document accepted.' : 'Document rejected.');
      }
    } catch (e) {
      onError(friendlyError(e));
    } finally {
      setWorking(null);
    }
  }

  const clean = scan === 'clean';
  return (
    <View style={styles.card}>
      <Text style={styles.title}>{title}</Text>
      <Text style={styles.text}>Scan: {scan} · Review: {review}</Text>
      <Button title="Open (audited, link lasts a minute)" variant="secondary" loading={working === 'open'} disabled={working !== null} onPress={() => run('open')} />
      {canReview ? (
        <>
          {!clean ? <Text style={styles.hint}>Open this document first. It is checked for safety when opened, then you can accept it.</Text> : null}
          <View style={styles.row}>
            <Button title="Accept" loading={working === 'accept'} disabled={working !== null || !clean} onPress={() => run('accept')} />
            <Button title="Reject" variant="danger" loading={working === 'reject'} disabled={working !== null || !note.trim()} onPress={() => run('reject')} />
          </View>
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
  title: { fontSize: 16, fontWeight: '700', color: colors.text },
  text: { fontSize: 13, color: colors.muted },
  hint: { fontSize: 13, color: colors.muted },
  row: { flexDirection: 'row', gap: spacing.sm },
});
