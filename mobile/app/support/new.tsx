import { useLocalSearchParams, useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { ScrollView, StyleSheet, Text } from 'react-native';

import { Button, Chip, Field, Notice } from '../../src/components/ui';
import { nextAutoTitle, ticketFormProblem } from '../../src/domain/support';
import { fetchCategories, openTicket, openTicketAbout, type Category, type SubjectType } from '../../src/features/support/api';
import { takeHandoff } from '../../src/features/support/handoff';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

export default function NewTicket() {
  const router = useRouter();
  const { orderId, subjectType, subjectId, subjectName } = useLocalSearchParams<{ orderId?: string; subjectType?: SubjectType; subjectId?: string; subjectName?: string }>();
  const about = subjectType && subjectId ? { type: subjectType, id: subjectId } : null;
  const [categories, setCategories] = useState<Category[]>([]);
  const [category, setCategory] = useState(orderId ? 'order_problem' : '');
  const [subject, setSubject] = useState('');
  const [autoTitle, setAutoTitle] = useState('');
  const [description, setDescription] = useState(() => takeHandoff() ?? '');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    fetchCategories()
      .then((list) => {
        setCategories(list);
        // Opened from an order: the problem type is already chosen, so its title is filled in too.
        const preset = list.find((c) => c.key === category);
        if (preset) { setSubject((cur) => nextAutoTitle(cur, '', preset.label)); setAutoTitle(preset.label); }
      })
      .catch((e) => setError(friendlyError(e)));
  }, []);

  async function submit() {
    if (!category) { setError('Choose what the problem is about.'); return; }
    const problem = ticketFormProblem(subject, description);
    if (problem) { setError(problem); return; }
    setBusy(true);
    setError('');
    try {
      const id = about
        ? await openTicketAbout(category, subject.trim(), description.trim(), about.type, about.id)
        : await openTicket(category, subject.trim(), description.trim(), orderId ?? null);
      router.replace(`/support/${id}`);
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setBusy(false);
    }
  }

  const chosen = categories.find((c) => c.key === category);

  // Picking what it is about also fills the short title, unless the person has already typed their own.
  function pickCategory(c: Category) {
    setCategory(c.key);
    setSubject((cur) => nextAutoTitle(cur, autoTitle, c.label));
    setAutoTitle(c.label);
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      {error ? <Notice tone="error">{error}</Notice> : null}
      <Text style={styles.label}>Message our team</Text>
      <Text style={styles.hint}>A person will reply here, in a chat. Not what you need? Try the YOUcart Assistant first from the Help page.</Text>
      <Text style={styles.label}>What is it about?</Text>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: spacing.sm }}>
        {categories.map((c) => <Chip key={c.key} label={c.label} selected={category === c.key} onPress={() => pickCategory(c)} />)}
      </ScrollView>
      {chosen ? <Text style={styles.hint}>{chosen.hint}</Text> : null}
      {orderId ? <Notice>This will be linked to your order, so our team can see it.</Notice> : null}
      {about ? <Notice>{`This is about ${about.type === 'seller' ? 'a seller' : `a ${about.type}`}${subjectName ? `: ${subjectName}` : ''}. Only our team will see your message. The other person is not told unless we need to ask them something, and we will not say who you are.`}</Notice> : null}
      <Field label="Short title (you can change it)" value={subject} onChangeText={setSubject} maxLength={120} />
      <Field label="What happened?" value={description} onChangeText={setDescription} multiline maxLength={2000} style={{ minHeight: 140, textAlignVertical: 'top' }} />
      <Text style={styles.hint}>Never send your PIN or password. We will never ask for them. You can add photos after you send this.</Text>
      <Button title="Send" onPress={submit} loading={busy} />
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: spacing.lg, gap: spacing.md },
  label: { fontSize: 15, fontWeight: '700', color: colors.text },
  hint: { fontSize: 13, color: colors.muted, lineHeight: 19 },
});
