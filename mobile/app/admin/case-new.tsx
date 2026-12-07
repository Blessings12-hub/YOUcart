import { useLocalSearchParams, useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { Button, Chip, Field, Notice, SectionTitle } from '../../src/components/ui';
import { CASE_KINDS, CASE_MIN_NOTE, caseNoteProblem, secretRequestWarning } from '../../src/domain/supportChat';
import { fetchCaseTemplates, startCase, type CaseTemplate } from '../../src/features/support/api';
import { friendlyError } from '../../src/lib/errors';
import { colors, radius, spacing } from '../../src/theme';

// Start a conversation with a person about one specific thing. They see it as "YOUcart team" and can reply in the chat.
export default function CaseNew() {
  const p = useLocalSearchParams<{ subjectType?: string; subjectId?: string; label?: string; recipient?: string; related?: string }>();
  const router = useRouter();
  const [templates, setTemplates] = useState<CaseTemplate[]>([]);
  const [kind, setKind] = useState('question');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  useEffect(() => { fetchCaseTemplates().then(setTemplates).catch(() => {}); }, []);
  const tpl = templates.find((t) => t.kind === kind);
  const min = CASE_MIN_NOTE[kind] ?? 0;
  const problem = caseNoteProblem(kind, note);
  const warn = secretRequestWarning(note);

  if (!p.subjectType || !p.subjectId) return <View style={styles.pad}><Notice tone="error">Open this from a listing, seller, report or dispute so we know what the message is about.</Notice></View>;

  async function send() {
    if (problem) { setError(problem); return; }
    setBusy(true); setError('');
    try {
      const id = await startCase(kind, p.subjectType!, p.subjectId!, note.trim(), p.recipient ?? null, p.related ?? null);
      router.replace({ pathname: '/admin/case/[id]', params: { id } });
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.pad} keyboardShouldPersistTaps="handled">
      <Text style={styles.meta}>About: {p.subjectType}{p.label ? ` · ${p.label}` : ''}</Text>
      <SectionTitle>What kind of message?</SectionTitle>
      <View style={styles.chips}>{CASE_KINDS.map((k) => <Chip key={k.key} label={k.label} selected={kind === k.key} onPress={() => setKind(k.key)} />)}</View>
      <Text style={styles.meta}>{CASE_KINDS.find((k) => k.key === kind)?.help}</Text>
      {tpl ? <View style={styles.preview}><Text style={styles.meta}>The person will see:</Text><Text style={styles.text}>{tpl.body}</Text></View> : null}
      <Field label={min > 0 ? `Your note (at least ${min} characters)` : 'Your note (optional)'} value={note} onChangeText={setNote} multiline maxLength={1000} style={{ minHeight: 100, textAlignVertical: 'top' }} />
      {warn ? <Notice tone="warning">{warn}</Notice> : null}
      <Notice>The person sees "YOUcart team", never your name. Do not mention who complained. Never ask for passwords, codes or card details.</Notice>
      {error ? <Notice tone="error">{error}</Notice> : null}
      <Button title="Send" onPress={send} loading={busy} disabled={!!warn} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  pad: { padding: spacing.lg, gap: spacing.md },
  meta: { color: colors.muted, fontSize: 13 },
  text: { color: colors.text },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
  preview: { backgroundColor: colors.surface, borderRadius: radius.md, borderWidth: 1, borderColor: colors.border, padding: spacing.md, gap: 4 },
});
