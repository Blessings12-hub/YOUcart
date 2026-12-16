import { useCallback, useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { OUTCOME_LABEL, stepBlocksStart } from '../domain/guided';
import { stepOverview, type GuidedSubject, type StepStatus } from '../features/guided/api';
import { friendlyError } from '../lib/errors';
import { colors, radius, spacing } from '../theme';
import { GuidedStep } from './GuidedStep';
import { Button, Notice, SectionTitle } from './ui';

// The list of guided steps for one application or listing, with a button to start or continue each.
export function GuidedPanel({ type, subject, canAct, only, onChanged, title = 'Guided steps' }: {
  type: GuidedSubject; subject: string; canAct: boolean; only?: string[]; onChanged?: () => void; title?: string;
}) {
  const [rows, setRows] = useState<StepStatus[] | null>(null);
  const [active, setActive] = useState<StepStatus | null>(null);
  const [error, setError] = useState('');

  const load = useCallback(() => {
    stepOverview(type, subject).then((r) => { setRows(r); setError(''); }).catch((e) => setError(friendlyError(e)));
  }, [type, subject]);
  useEffect(load, [load]);

  if (active) {
    return <GuidedStep script={active.script} subject={subject} session={active.open_session && active.by_me ? active.open_session : null}
      onClose={(changed) => { setActive(null); load(); if (changed) onChanged?.(); }} />;
  }
  const list = (rows ?? []).filter((r) => !only || only.includes(r.script));
  return (
    <View style={styles.box}>
      <SectionTitle>{title}</SectionTitle>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {rows && list.length === 0 ? <Text style={styles.muted}>No steps apply here.</Text> : null}
      {list.map((r) => {
        const blocked = stepBlocksStart(r);
        const done = r.status === 'passed';
        return (
          <View key={r.script} style={styles.row}>
            <View style={{ flex: 1 }}>
              <Text style={styles.text}>{r.title}</Text>
              <Text style={[styles.muted, done ? styles.ok : r.status === 'not_done' ? null : styles.bad]}>{OUTCOME_LABEL[r.status] ?? r.status}</Text>
              {blocked ? <Text style={styles.muted}>{blocked}</Text> : null}
            </View>
            {canAct && !done && !blocked ? <Button compact title={r.open_session && r.by_me ? 'Continue' : r.status === 'not_done' ? 'Start' : 'Repeat'} onPress={() => setActive(r)} /> : null}
          </View>
        );
      })}
      {!canAct ? <Text style={styles.muted}>Claim the file to run these steps.</Text> : null}
    </View>
  );
}

const styles = StyleSheet.create({
  box: { gap: spacing.sm, padding: spacing.md, borderRadius: radius.sm, backgroundColor: colors.background, borderWidth: 1, borderColor: colors.border },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm },
  text: { fontSize: 14, color: colors.text },
  muted: { fontSize: 13, color: colors.muted },
  ok: { color: colors.primary },
  bad: { color: '#b3261e' },
});
