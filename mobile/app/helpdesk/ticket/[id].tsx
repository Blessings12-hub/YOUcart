import { useFocusEffect, useLocalSearchParams } from 'expo-router';
import { useCallback, useRef, useState } from 'react';
import { Image, RefreshControl, ScrollView, StyleSheet, Switch, Text, View } from 'react-native';

import { useAuth } from '../../../src/auth/AuthProvider';
import { useLiveRefresh } from '../../../src/hooks/useLiveRefresh';
import { Button, Chip, Field, Notice, SectionTitle } from '../../../src/components/ui';
import { RESOLUTION_CODES, escalateProblem, messageProblem, resolveProblem, staffStatusLabel } from '../../../src/domain/support';
import { supportNumberMessage } from '../../../src/domain/supportChat';
import {
  claimTicket, escalateTicket, evidenceLink, fetchStaffTicket, fetchSupportContacts, resolveTicket, setTicketStatus, staffReply,
  type SupportContact,
} from '../../../src/features/support/api';
import { friendlyError } from '../../../src/lib/errors';
import { colors, radius, spacing } from '../../../src/theme';

export default function StaffTicketScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { userId } = useAuth();
  const [d, setD] = useState<any>(null);
  const [links, setLinks] = useState<Record<string, string>>({});
  const [numbers, setNumbers] = useState<SupportContact[]>([]);
  const [text, setText] = useState('');
  const [internal, setInternal] = useState(false);
  const [reason, setReason] = useState('');
  const [code, setCode] = useState('fixed');
  const [note, setNote] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  const [refreshing, setRefreshing] = useState(false);

  const signed = useRef<Record<string, string>>({});
  const load = useCallback(async () => {
    if (!id) return;
    try {
      const r = await fetchStaffTicket(id);
      setD(r);
      const fresh = (r.attachments as any[]).filter((a) => !signed.current[a.id]);
      const entries = await Promise.all(fresh.map(async (a) => [a.id, await evidenceLink(a.path).catch(() => '')] as const));
      for (const [k, v] of entries) if (v) signed.current[k] = v;
      setLinks({ ...signed.current });
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    }
  }, [id]);
  useFocusEffect(useCallback(() => { void load(); fetchSupportContacts().then(setNumbers).catch(() => setNumbers([])); }, [load]));
  useLiveRefresh(load);

  async function run(fn: () => Promise<unknown>, after?: () => void) {
    setBusy(true);
    setError('');
    try { await fn(); after?.(); await load(); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  if (!d) return <ScrollView style={styles.screen} contentContainerStyle={styles.content}>{error ? <Notice tone="error">{error}</Notice> : <Text style={styles.meta}>Loading…</Text>}</ScrollView>;

  // Instant feedback for the common slips; the database applies the same rules.
  function check(problem: string | null, job: () => Promise<unknown>, after?: () => void) {
    if (problem) { setError(problem); return; }
    void run(job, after);
  }

  const t = d.ticket;
  const finished = t.status === 'resolved' || t.status === 'closed';
  const mine = t.assigned_to === userId;
  const youEscalated = t.escalated_by === userId;

  return (
    <ScrollView
      style={styles.screen}
      contentContainerStyle={styles.content}
      keyboardShouldPersistTaps="handled"
      refreshControl={<RefreshControl refreshing={refreshing} onRefresh={() => { setRefreshing(true); load().finally(() => setRefreshing(false)); }} tintColor={colors.primary} />}
    >
      {error ? <Notice tone="error">{error}</Notice> : null}
      <View style={styles.card}>
        <Text style={styles.title}>{t.ref} · {t.subject}</Text>
        <Text style={styles.meta}>{staffStatusLabel(t.status)} · {t.priority} · {d.requester.name} ({d.requester.verification}, {d.requester.account_state})</Text>
        {t.order_ref ? <Text style={styles.meta}>Order {t.order_ref}</Text> : null}
        <Text style={styles.meta}>{t.assigned_name ? `With ${t.assigned_name}` : 'Nobody has taken this yet'} · first reply due {String(t.due_at).slice(0, 16).replace('T', ' ')}</Text>
        {d.requester.other_open_tickets > 0 ? <Text style={styles.meta}>This person has {d.requester.other_open_tickets} other open ticket(s).</Text> : null}
        {t.escalation_reason ? <Text style={styles.meta}>Escalated: {t.escalation_reason}</Text> : null}
        {t.customer_rating ? <Text style={styles.meta}>Customer rated {t.customer_rating}/5{t.customer_comment ? `: ${t.customer_comment}` : ''}</Text> : null}
      </View>

      {(d.messages as any[]).map((m) => (
        <View key={m.id} style={[styles.bubble, m.internal ? styles.note : m.role === 'staff' ? styles.staff : styles.customer]}>
          <Text style={styles.meta}>{m.internal ? 'Internal note' : m.role === 'staff' ? 'Staff' : 'Customer'} · {m.author} · {String(m.at).slice(0, 16).replace('T', ' ')}</Text>
          <Text style={styles.body}>{m.body}</Text>
        </View>
      ))}
      <View style={styles.row}>
        {(d.attachments as any[]).map((a) => (links[a.id] ? <Image key={a.id} source={{ uri: links[a.id] }} style={styles.thumb} /> : null))}
      </View>

      {!finished && t.requester_id && t.requester_id === userId ? <Notice>This is your own ticket, so you cannot reply as staff. Another staff member needs to answer it.</Notice> : null}
      {!finished && !t.assigned_to && !(t.status === 'escalated' && youEscalated) ? (
        <Button title="Take this ticket" loading={busy} onPress={() => run(() => claimTicket(t.id))} />
      ) : null}
      {t.status === 'escalated' && youEscalated ? <Notice>You escalated this one. A different person needs to take it and resolve it.</Notice> : null}

      {!finished && (mine || (!t.assigned_to && !(t.status === 'escalated' && youEscalated))) && t.requester_id !== userId ? (
        <>
          <SectionTitle>Chat with the customer</SectionTitle>
          {!mine && !t.assigned_to ? <Text style={styles.meta}>Nobody has taken this yet. Sending a message takes it for you.</Text> : null}
          {numbers.length > 0 ? (
            <>
              <Text style={styles.meta}>Tap a support number to add it to your message. The customer can tap it to call.</Text>
              <View style={styles.row}>
                {numbers.map((n) => (
                  <Chip key={n.id} label={`${n.label}: ${n.phone}`} selected={false} onPress={() => setText((cur) => (cur.trim() ? `${cur.trim()}\n` : '') + supportNumberMessage(n.label, n.phone, n.hours))} />
                ))}
              </View>
            </>
          ) : null}
          <Field label="Message" value={text} onChangeText={setText} multiline style={{ minHeight: 90, textAlignVertical: 'top' }} />
          <View style={styles.rowCenter}>
            <Switch value={internal} onValueChange={setInternal} />
            <Text style={styles.body}>Internal note (the customer will not see it)</Text>
          </View>
          <Button title={internal ? 'Save note' : 'Send to customer'} loading={busy} onPress={() => check(messageProblem(text), () => staffReply(t.id, text, internal), () => setText(''))} />
          {t.status === 'waiting_on_customer' ? <Button title="Customer replied: back to in progress" variant="secondary" onPress={() => run(() => setTicketStatus(t.id, 'in_progress'))} /> : null}
        </>
      ) : null}

      {!finished && mine ? (
        <>
          <SectionTitle>Resolve</SectionTitle>
          <View style={styles.row}>
            {RESOLUTION_CODES.map((r) => <Chip key={r.key} label={r.label} selected={code === r.key} onPress={() => setCode(r.key)} />)}
          </View>
          <Field label="What was done (the customer will read this)" value={note} onChangeText={setNote} multiline />
          <Button title="Mark resolved" loading={busy} disabled={youEscalated} onPress={() => check(resolveProblem(note), () => resolveTicket(t.id, code, note), () => setNote(''))} />

          {t.status !== 'escalated' ? (
            <>
              <SectionTitle>Need a second person?</SectionTitle>
              <Field label="Why (at least 10 characters)" value={reason} onChangeText={setReason} multiline />
              <Button title="Escalate" variant="secondary" loading={busy} onPress={() => check(escalateProblem(reason), () => escalateTicket(t.id, reason), () => setReason(''))} />
            </>
          ) : null}
        </>
      ) : null}

      <SectionTitle>History</SectionTitle>
      {(d.events as any[]).map((e, i) => (
        <Text key={i} style={styles.meta}>{String(e.at).slice(0, 16).replace('T', ' ')} · {e.actor ?? 'system'} · {e.event}</Text>
      ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.md, gap: 4, borderWidth: 1, borderColor: colors.border },
  title: { fontSize: 18, fontWeight: '700', color: colors.text },
  body: { fontSize: 15, color: colors.text, lineHeight: 22, flexShrink: 1 },
  meta: { fontSize: 12, color: colors.muted, lineHeight: 18 },
  bubble: { borderRadius: radius.md, padding: spacing.md, gap: 4 },
  customer: { backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  staff: { backgroundColor: colors.primarySoft },
  note: { backgroundColor: colors.warningSoft },
  row: { flexDirection: 'row', gap: spacing.sm, flexWrap: 'wrap' },
  rowCenter: { flexDirection: 'row', gap: spacing.sm, alignItems: 'center' },
  thumb: { width: 90, height: 90, borderRadius: radius.sm },
});
