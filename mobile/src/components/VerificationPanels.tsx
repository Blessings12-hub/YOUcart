import { useCallback, useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import {
  CALL_OUTCOMES, CONTACT_ROLE_LABEL, checkLabel, outstanding, type CheckResult, type SubjectType,
} from '../domain/verificationChecks';
import {
  fetchChecklist, fetchContactOverview, recordCall, recordCheck, type ChecklistItem, type ContactOverview,
} from '../features/verification-checks/api';
import { friendlyError } from '../lib/errors';
import { colors, radius, spacing } from '../theme';
import { Button, Chip, Field, Notice, SectionTitle } from './ui';

const CONTACT_LABEL: Record<string, string> = { call: 'Phone call', sms: 'Text message', whatsapp: 'WhatsApp', email: 'Email' };

// Telephone verification: the numbers the applicant gave, the call log, and a form for the officer who has claimed the file.
// Opening the numbers is recorded in the audit trail by the database.
export function ContactPanel({ type, id, canAct, onChanged }: { type: SubjectType; id: string; canAct: boolean; onChanged?: () => void }) {
  const [data, setData] = useState<ContactOverview | null>(null);
  const [role, setRole] = useState('');
  const [outcome, setOutcome] = useState('');
  const [notes, setNotes] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [message, setMessage] = useState('');

  async function show() {
    setBusy(true); setError('');
    try { setData(await fetchContactOverview(type, id)); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }
  async function save() {
    if (!role || !outcome) return setError('Choose who you called and what happened.');
    if (notes.trim().length < 10) return setError('Write what was said on the call (at least a short sentence).');
    setBusy(true); setError(''); setMessage('');
    try {
      await recordCall(type, id, role, outcome, notes.trim());
      setNotes(''); setOutcome(''); setMessage('Call recorded.');
      setData(await fetchContactOverview(type, id));
      onChanged?.();
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <View style={styles.box}>
      <SectionTitle>Telephone verification</SectionTitle>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {message ? <Notice>{message}</Notice> : null}
      {!data ? (
        <Button title="Show numbers and call log (this is recorded)" variant="secondary" disabled={busy} onPress={show} />
      ) : (
        <>
          <View style={styles.card}>
            {data.numbers.map((n) => (
              <Text key={n.role} style={styles.text}>{CONTACT_ROLE_LABEL[n.role] ?? n.role}: {n.number ?? 'not given'}</Text>
            ))}
            <Text style={styles.text}>Prefers: {data.preferred ? CONTACT_LABEL[data.preferred] ?? data.preferred : 'not said'}</Text>
            {data.email ? <Text style={styles.text}>Email: {data.email}</Text> : null}
          </View>
          {data.history.length === 0 ? <Text style={styles.muted}>No calls recorded yet.</Text> : data.history.map((h) => (
            <View key={h.id} style={styles.card}>
              <Text style={styles.text}>{CONTACT_ROLE_LABEL[h.role] ?? h.role} · {CALL_OUTCOMES.find((o) => o.key === h.outcome)?.label ?? h.outcome}</Text>
              <Text style={styles.muted}>{h.number} · {h.officer} · {new Date(h.at).toLocaleString('en-GB')}</Text>
              <Text style={styles.text}>{h.notes}</Text>
            </View>
          ))}
          {canAct ? (
            <>
              <Text style={styles.muted}>Record a call</Text>
              <View style={styles.chips}>
                {data.numbers.filter((n) => n.number).map((n) => <Chip key={n.role} label={CONTACT_ROLE_LABEL[n.role] ?? n.role} selected={role === n.role} onPress={() => setRole(n.role)} />)}
              </View>
              <View style={styles.chips}>
                {CALL_OUTCOMES.map((o) => <Chip key={o.key} label={o.label} selected={outcome === o.key} onPress={() => setOutcome(o.key)} />)}
              </View>
              <Field label="What was said" value={notes} onChangeText={setNotes} multiline />
              <Button title="Save call record" disabled={busy} onPress={save} />
              <Text style={styles.muted}>Call records cannot be edited afterwards. If you made a mistake, record a new call.</Text>
            </>
          ) : null}
        </>
      )}
    </View>
  );
}

// The independent checks. A check counts only when its latest result is "passed".
export function ChecklistPanel({
  type, id, required, canAct, onChanged,
}: { type: SubjectType; id: string; required: readonly string[]; canAct: boolean; onChanged?: () => void }) {
  const [items, setItems] = useState<ChecklistItem[] | null>(null);
  const [check, setCheck] = useState('');
  const [result, setResult] = useState('');
  const [notes, setNotes] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(() => { fetchChecklist(type, id).then(setItems).catch((e) => setError(friendlyError(e))); }, [type, id]);
  useEffect(load, [load]);

  async function save() {
    if (!check || !result) return setError('Choose the check and the result.');
    if (notes.trim().length < 5) return setError('Write what you checked and found.');
    setBusy(true); setError('');
    try { await recordCheck(type, id, check, result, notes.trim()); setNotes(''); setResult(''); load(); onChanged?.(); }
    catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  const left = items ? outstanding(items, required) : [];
  const mark = (r: CheckResult) => (r === 'passed' ? '✓ passed' : r === 'failed' ? '✗ failed' : r === 'inconclusive' ? '? inconclusive' : '– not done');
  return (
    <View style={styles.box}>
      <SectionTitle>Checks before approval</SectionTitle>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {items ? (
        <>
          {items.filter((i) => required.includes(i.check) || i.result).map((i) => (
            <View key={i.check} style={styles.row}>
              <Text style={[styles.text, { flex: 1 }]}>{checkLabel(i.check)}{required.includes(i.check) ? '' : ' (extra)'}</Text>
              <Text style={[styles.mark, i.result === 'passed' ? styles.ok : i.result ? styles.bad : null]}>{mark(i.result)}</Text>
            </View>
          ))}
          {left.length > 0 ? <Notice tone="warning">Still to pass: {left.map(checkLabel).join(', ')}.</Notice> : <Notice>Every required check has passed.</Notice>}
          {canAct ? (
            <>
              <View style={styles.chips}>
                {items.map((i) => <Chip key={i.check} label={checkLabel(i.check)} selected={check === i.check} onPress={() => setCheck(i.check)} />)}
              </View>
              <View style={styles.chips}>
                {['passed', 'failed', 'inconclusive'].map((r) => <Chip key={r} label={r} selected={result === r} onPress={() => setResult(r)} />)}
              </View>
              <Field label="What you checked and found" value={notes} onChangeText={setNotes} multiline />
              <Button title="Save check" disabled={busy} onPress={save} />
            </>
          ) : null}
        </>
      ) : <Text style={styles.muted}>Loading…</Text>}
    </View>
  );
}

const styles = StyleSheet.create({
  box: { gap: spacing.sm },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.md, gap: 2, borderWidth: 1, borderColor: colors.border },
  text: { color: colors.text, fontSize: 14 },
  muted: { color: colors.muted, fontSize: 13 },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  row: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingVertical: 2 },
  mark: { fontSize: 13, color: colors.muted, fontWeight: '600' },
  ok: { color: colors.primary },
  bad: { color: '#b3261e' },
});
