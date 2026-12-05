import { useFocusEffect, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { Bubble, ChatThread } from '../../../src/components/ChatThread';
import { Button, ButtonRow, Chip, Field, Notice } from '../../../src/components/ui';
import { caseKindLabel, replyByLabel, secretRequestWarning } from '../../../src/domain/supportChat';
import { claimCase, closeCase, fetchCaseDetail, replyToCase, type CaseDetail } from '../../../src/features/support/api';
import { friendlyError } from '../../../src/lib/errors';
import { colors, radius, spacing } from '../../../src/theme';

const CODES = [
  { key: 'fixed', label: 'Sorted out' },
  { key: 'explained', label: 'Explained' },
  { key: 'no_action', label: 'No action needed' },
  { key: 'duplicate', label: 'Duplicate' },
  { key: 'customer_withdrew', label: 'Person withdrew' },
  { key: 'not_resolvable', label: 'Cannot be resolved' },
];

// Staff side of one conversation. The person only ever sees "YOUcart team"; names show here for staff only.
export default function CaseScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const router = useRouter();
  const [d, setD] = useState<CaseDetail | null>(null);
  const [text, setText] = useState('');
  const [internal, setInternal] = useState(false);
  const [closing, setClosing] = useState(false);
  const [code, setCode] = useState('fixed');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const load = useCallback(async () => {
    try { setD(await fetchCaseDetail(String(id))); setError(''); } catch (e) { setError(friendlyError(e)); }
  }, [id]);
  useFocusEffect(useCallback(() => { load(); }, [load]));

  async function run(fn: () => Promise<unknown>) {
    setBusy(true); setError('');
    try { await fn(); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  if (!d) return <View style={styles.pad}>{error ? <Notice tone="error">{error}</Notice> : <Text style={styles.meta}>Loading…</Text>}</View>;
  const t = d.ticket;
  const open = t.status !== 'resolved' && t.status !== 'closed';
  const warn = !internal ? secretRequestWarning(text) : null;

  const bubbles: Bubble[] = d.messages.map((m) => ({
    id: m.id, mine: m.role === 'staff', name: m.role === 'staff' ? m.author : d.person.name, text: m.body, at: m.at, internal: m.internal,
  }));

  const header = (
    <View style={styles.head}>
      <Text style={styles.title}>{t.fromStaff ? caseKindLabel(t.kind) : 'Complaint'} · {t.subjectLabel ?? t.subject}</Text>
      <Text style={styles.meta}>
        {t.ref} · with {d.person.name} ({d.person.accountState}) · {t.status.replace('_', ' ')}
        {t.startedBy ? ` · started by ${t.startedBy}` : ''}{t.assignedName ? ` · taken by ${t.assignedName}` : ' · not taken'}
      </Text>
      {replyByLabel(t.replyBy) ? <Text style={styles.meta}>{replyByLabel(t.replyBy)}</Text> : null}
      {t.resolutionCode ? <Text style={styles.meta}>Closed: {t.resolutionCode.replace('_', ' ')}{t.resolutionNote ? ` — ${t.resolutionNote}` : ''}</Text> : null}
      {t.relatedTicket ? (
        <Button title="Open the related conversation" variant="secondary" compact onPress={() => router.push({ pathname: '/admin/case/[id]', params: { id: t.relatedTicket! } })} />
      ) : null}
      {!t.fromStaff && t.subjectType !== 'none' ? (
        <Notice>This is a complaint. Never tell the other side who complained. Contact them with a new conversation of your own.</Notice>
      ) : null}
      {error ? <Notice tone="error">{error}</Notice> : null}
    </View>
  );

  const footer = closing ? (
    <View style={styles.head}>
      <View style={styles.chips}>{CODES.map((c) => <Chip key={c.key} label={c.label} selected={code === c.key} onPress={() => setCode(c.key)} />)}</View>
      <Field label="Closing note (the person sees it)" value={note} onChangeText={setNote} multiline maxLength={500} />
      <ButtonRow>
        <Button title="Back" variant="secondary" onPress={() => setClosing(false)} disabled={busy} />
        <Button title="Close" loading={busy} onPress={() => run(async () => { await closeCase(t.id, code, note); setClosing(false); })} />
      </ButtonRow>
    </View>
  ) : open ? (
    <View style={styles.head}>
      {!t.assignedTo ? <Button title="Take this" loading={busy} onPress={() => run(() => claimCase(t.id))} /> : null}
      <ButtonRow>
        <Chip label={internal ? 'Internal note (person cannot see)' : 'Reply to the person'} selected={internal} onPress={() => setInternal(!internal)} />
        <Button title="Close…" variant="secondary" compact onPress={() => setClosing(true)} />
      </ButtonRow>
      {warn ? <Notice tone="warning">{warn}</Notice> : null}
    </View>
  ) : null;

  return (
    <ChatThread
      bubbles={bubbles}
      header={header}
      footer={footer}
      composer={open && !closing ? {
        value: text, onChange: setText, busy, placeholder: internal ? 'Write a note for staff only' : 'Write to the person',
        onSend: () => run(async () => { await replyToCase(t.id, text.trim(), internal); setText(''); }),
      } : undefined}
      closedNotice={open ? undefined : 'This conversation is closed.'}
    />
  );
}

const styles = StyleSheet.create({
  pad: { padding: spacing.lg },
  head: { gap: spacing.sm, backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md },
  title: { fontWeight: '700', color: colors.text },
  meta: { color: colors.muted, fontSize: 13 },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
