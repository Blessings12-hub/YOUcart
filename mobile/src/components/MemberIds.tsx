import { useEffect, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { idLabel, idShareText, type MemberId } from '../domain/memberId';
import { fetchMyMemberIds, fetchPublicCode, fetchStaffMemberCodes } from '../features/member-ids/api';
import { shareOrCopy } from '../lib/shareCode';
import { colors, radius, spacing } from '../theme';

// One slim line: the label on the left, the number (press and hold to copy) and a small Share link on the right.
function IdRow({ id }: { id: MemberId }) {
  const [note, setNote] = useState('');
  return (
    <View>
      <View style={styles.row}>
        <Text style={styles.label} numberOfLines={1}>{idLabel(id)}</Text>
        <Text selectable style={styles.code} numberOfLines={1}>{id.code}</Text>
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={`Share or copy ${idLabel(id)}`}
          hitSlop={10}
          onPress={async () => {
            const r = await shareOrCopy(idShareText(id));
            setNote(r === 'copied' ? 'Copied.' : r === 'failed' ? 'Could not share. Press and hold the number to copy it.' : '');
          }}
        >
          <Text style={styles.buttonText}>Share</Text>
        </Pressable>
      </View>
      {note ? <Text style={styles.note}>{note}</Text> : null}
    </View>
  );
}

// Your own ID numbers, for the profile and the staff home. Quote one when you message support.
export function MyMemberIds() {
  const [ids, setIds] = useState<MemberId[] | null>(null);
  useEffect(() => {
    let alive = true;
    fetchMyMemberIds().then((r) => alive && setIds(r)).catch(() => alive && setIds([]));
    return () => { alive = false; };
  }, []);
  if (!ids || ids.length === 0) return null;
  return (
    <View style={styles.card}>
      <Text style={styles.heading}>Your ID numbers <Text style={styles.hint}>· quote one when you contact support</Text></Text>
      {ids.map((id) => <IdRow key={id.code} id={id} />)}
    </View>
  );
}

// One small line on a seller's or business's public page.
export function PublicIdLine({ kind, subject }: { kind: 'seller' | 'business'; subject: string | undefined }) {
  const [code, setCode] = useState<string | null>(null);
  useEffect(() => {
    if (!subject) return;
    let alive = true;
    fetchPublicCode(kind, subject).then((c) => alive && setCode(c)).catch(() => undefined);
    return () => { alive = false; };
  }, [kind, subject]);
  if (!code) return null;
  return <Text selectable style={styles.publicLine}>{kind === 'seller' ? 'Seller ID' : 'Business ID'}: {code}</Text>;
}

// For staff on a person's profile: all the numbers that belong to them.
export function StaffMemberCodes({ userId }: { userId: string }) {
  const [ids, setIds] = useState<MemberId[]>([]);
  useEffect(() => {
    let alive = true;
    fetchStaffMemberCodes(userId).then((r) => alive && setIds(r)).catch(() => undefined);
    return () => { alive = false; };
  }, [userId]);
  if (ids.length === 0) return null;
  return (
    <View style={{ gap: 2 }}>
      {ids.map((id) => <Text key={id.code} selectable style={styles.publicLine}>{idLabel(id)}: {id.code}</Text>)}
    </View>
  );
}

const styles = StyleSheet.create({
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, paddingHorizontal: spacing.md, paddingVertical: spacing.sm, gap: 4 },
  heading: { fontSize: 13, fontWeight: '700', color: colors.text },
  hint: { fontSize: 12, fontWeight: '400', color: colors.muted },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, minHeight: 28 },
  label: { fontSize: 12, color: colors.muted, flexShrink: 1 },
  code: { flex: 1, fontSize: 14, fontWeight: '700', color: colors.text, letterSpacing: 0.3, textAlign: 'right' },
  note: { fontSize: 11, color: colors.muted },
  buttonText: { color: colors.primary, fontWeight: '700', fontSize: 13 },
  publicLine: { fontSize: 12, color: colors.muted },
});
