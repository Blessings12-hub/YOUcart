import { useFocusEffect, useLocalSearchParams } from 'expo-router';
import { useCallback, useRef, useState } from 'react';
import { Image, StyleSheet, Text, View } from 'react-native';

import { useAuth } from '../../src/auth/AuthProvider';
import { useLiveRefresh } from '../../src/hooks/useLiveRefresh';
import { Bubble, ChatThread } from '../../src/components/ChatThread';
import { SupportNumbers } from '../../src/components/SupportNumbers';
import { Button, Chip, Field, Notice } from '../../src/components/ui';
import {
  MAX_ATTACHMENTS, customerCanRate, customerCanReply, customerStatusLabel, messageProblem, resolutionLabel,
} from '../../src/domain/support';
import { caseKindLabel, replyByLabel, senderLabel } from '../../src/domain/supportChat';
import {
  attachPhoto, closeMyTicket, evidenceLink, fetchTicket, rateTicket, replyToTicket,
  type TicketDetail, type TicketMessage,
} from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// A conversation with our team, as a chat. It opens from a ticket you started, a message our team started about
// something specific, or a notification. Our team is shown as "YOUcart team", never by a person's name.
export default function TicketScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { userId } = useAuth();
  const [ticket, setTicket] = useState<TicketDetail | null>(null);
  const [messages, setMessages] = useState<TicketMessage[]>([]);
  const [files, setFiles] = useState<{ id: string; path: string }[]>([]);
  const [links, setLinks] = useState<Record<string, string>>({});
  const [text, setText] = useState('');
  const [comment, setComment] = useState('');
  const [stars, setStars] = useState(0);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  const signed = useRef<Record<string, string>>({});
  const load = useCallback(async () => {
    if (!id) return;
    try {
      const r = await fetchTicket(id);
      setTicket(r.ticket);
      setMessages(r.messages);
      setFiles(r.files);
      const fresh = r.files.filter((f) => !signed.current[f.id]);
      const entries = await Promise.all(fresh.map(async (f) => [f.id, await evidenceLink(f.path).catch(() => '')] as const));
      for (const [k, v] of entries) if (v) signed.current[k] = v;
      setLinks({ ...signed.current });
      setError('');
    } catch (e) {
      setError(friendlyError(e));
    }
  }, [id]);
  useFocusEffect(useCallback(() => { void load(); }, [load]));
  useLiveRefresh(load);

  async function run(fn: () => Promise<unknown>, after?: () => void) {
    setBusy(true);
    setError('');
    try {
      await fn();
      after?.();
      await load();
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setBusy(false);
    }
  }

  if (!ticket) {
    return <View style={styles.pad}>{error ? <Notice tone="error">{error}</Notice> : <Text style={styles.meta}>Loading…</Text>}</View>;
  }

  const bubbles: Bubble[] = messages.map((m) => ({ id: m.id, mine: m.role === 'customer', name: senderLabel(m.role, m.role === 'customer'), text: m.body, at: m.createdAt }));
  const open = customerCanReply(ticket.status);
  const reply = replyByLabel(ticket.status === 'waiting_on_customer' ? ticket.replyBy : null);

  return (
    <ChatThread
      bubbles={bubbles}
      header={(
        <View style={{ gap: spacing.sm }}>
          <Text style={styles.title}>{ticket.kind ? `${caseKindLabel(ticket.kind)}${ticket.subjectLabel ? `: ${ticket.subjectLabel}` : ''}` : ticket.subject}</Text>
          <Text style={styles.status}>{ticket.ref} · {customerStatusLabel(ticket.status)}</Text>
          {reply ? <Notice>{reply}. If we do not hear back, this will be closed. You can write to us again any time.</Notice> : null}
          {ticket.status === 'resolved' || ticket.status === 'closed' ? (
            <View style={styles.card}>
              <Text style={styles.bold}>{resolutionLabel(ticket.resolutionCode) || 'Closed'}</Text>
              {ticket.resolutionNote ? <Text style={styles.body}>{ticket.resolutionNote}</Text> : null}
              {ticket.status === 'resolved' ? <Text style={styles.meta}>Not sorted? Reply below within a week and we will look again.</Text> : null}
            </View>
          ) : null}
          <Text style={styles.meta}>Our team will only ever write to you here in the app. We never ask for your password, PIN, codes or card details.</Text>
        </View>
      )}
      footer={(
        <View style={{ gap: spacing.sm, marginTop: spacing.sm }}>
          {error ? <Notice tone="error">{error}</Notice> : null}
          {files.length > 0 ? <Text style={styles.bold}>Photos you added</Text> : null}
          <View style={styles.row}>
            {files.map((f) => (links[f.id] ? <Image key={f.id} source={{ uri: links[f.id] }} style={styles.thumb} /> : null))}
          </View>
          {open && files.length < MAX_ATTACHMENTS && userId ? (
            <Button title="Add a photo" variant="secondary" loading={busy} onPress={() => run(() => attachPhoto(userId, ticket.id))} />
          ) : null}
          {open ? <Button title="I no longer need help" variant="secondary" loading={busy} onPress={() => run(() => closeMyTicket(ticket.id))} /> : null}
          {customerCanRate(ticket.status, ticket.resolutionCode, ticket.rating) ? (
            <View style={styles.card}>
              <Text style={styles.bold}>How did we do?</Text>
              <View style={styles.row}>
                {[1, 2, 3, 4, 5].map((n) => <Chip key={n} label={`${n}`} selected={stars === n} onPress={() => setStars(n)} />)}
              </View>
              <Text style={styles.meta}>1 is poor, 5 is excellent.</Text>
              <Field label="Comment (optional)" value={comment} onChangeText={setComment} maxLength={500} />
              <Button title="Send my rating" loading={busy} disabled={stars === 0} onPress={() => run(() => rateTicket(ticket.id, stars, comment))} />
            </View>
          ) : null}
          {ticket.rating ? <Text style={styles.meta}>You rated this {ticket.rating} out of 5. Thank you.</Text> : null}
          {!open ? <SupportNumbers /> : null}
        </View>
      )}
      composer={open ? {
        value: text, onChange: setText, busy, placeholder: 'Write a message',
        onSend: () => {
          const problem = messageProblem(text);
          if (problem) { setError(problem); return; }
          void run(() => replyToTicket(ticket.id, text), () => setText(''));
        },
      } : undefined}
      closedNotice={open ? undefined : 'This conversation is closed. Use the Help page to start a new one.'}
    />
  );
}

const styles = StyleSheet.create({
  pad: { padding: spacing.lg },
  title: { fontSize: 18, fontWeight: '700', color: colors.text },
  status: { fontSize: 14, color: colors.primary, fontWeight: '700' },
  bold: { fontSize: 15, fontWeight: '700', color: colors.text },
  body: { fontSize: 15, color: colors.text, lineHeight: 22 },
  meta: { fontSize: 12, color: colors.muted },
  card: { backgroundColor: colors.surface, borderRadius: radius.md, padding: spacing.md, gap: spacing.sm, borderWidth: 1, borderColor: colors.border },
  row: { flexDirection: 'row', gap: spacing.sm, flexWrap: 'wrap' },
  thumb: { width: 90, height: 90, borderRadius: radius.sm },
});
