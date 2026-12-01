import { useEffect, useState } from 'react';
import { Pressable, StyleSheet, Text, View } from 'react-native';

import { idLabel, idShareText, type MemberId } from '../domain/memberId';
import { fetchMyMemberIds, fetchPublicCode, fetchStaffMemberCodes } from '../features/member-ids/api';
import { shareOrCopy } from '../lib/shareCode';
import { colors, radius, spacing } from '../theme';

// One row: the label, the number in large type, and a Share button.
function IdRow({ id }: { id: MemberId }) {
  const [note, setNote] = useState('');
  return (
    <View style={styles.row}>
      <View style={{ flex: 1 }}>
        <Text style={styles.label}>{idLabel(id)}</Text>
        <Text selectable style={styles.code}>{id.code}</Text>
        {note ? <Text style={styles.note}>{note}</Text> : null}
      </View>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={`Share or copy ${idLabel(id)}`}
        hitSlop={8}
        onPress={async () => {
          const r = await shareOrCopy(idShareText(id));
          setNote(r === 'copied' ? 'Copied.' : r === 'failed' ? 'Could not share. Press and hold the number to copy it.' : '');
        }}
        style={styles.button}
      >
        <Text style={styles.buttonText}>Share</Text>
      </Pressable>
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
      <Text style={styles.heading}>Your ID numbers</Text>
      <Text style={styles.hint}>Quote one when you contact support so we can find you fast. It only names you; it never gives anyone access.</Text>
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
  card: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: spacing.sm },
  heading: { fontSize: 16, fontWeight: '700', color: colors.text },
  hint: { fontSize: 13, color: colors.muted, lineHeight: 18 },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm },
  label: { fontSize: 13, color: colors.muted },
  code: { fontSize: 20, fontWeight: '700', color: colors.text, letterSpacing: 0.5 },
  note: { fontSize: 12, color: colors.muted },
  button: { paddingHorizontal: spacing.md, paddingVertical: spacing.sm, borderRadius: radius.md, borderWidth: 1, borderColor: colors.primary },
  buttonText: { color: colors.primary, fontWeight: '700', fontSize: 14 },
  publicLine: { fontSize: 13, color: colors.muted },
});
