import { useCallback, useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { answerProblem, CLAIM_CHOICES, documentHint, nextQuestion, OUTCOME_LABEL } from '../domain/guided';
import { answerStep, finishStep, getStep, startStep, type GuidedResult, type GuidedSession } from '../features/guided/api';
import { friendlyError } from '../lib/errors';
import { colors, radius, spacing } from '../theme';
import { Button, Chip, Field, Notice, SectionTitle } from './ui';

// One guided step. The system gives every question; the officer types only what the person said or what the document shows.
// The system never shows what the application says, and it works out the result itself.
export function GuidedStep({ script, subject, session: existing, onClose }: { script: string; subject: string; session?: string | null; onClose: (changed: boolean) => void }) {
  const [s, setS] = useState<GuidedSession | null>(null);
  const [value, setValue] = useState('');
  const [claim, setClaim] = useState<'passed' | 'failed' | 'inconclusive' | ''>('');
  const [result, setResult] = useState<GuidedResult | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');

  const open = useCallback(async () => {
    setBusy(true); setError('');
    try { setS(existing ? await getStep(existing) : await startStep(script, subject)); }
    catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }, [script, subject, existing]);
  useEffect(() => { open(); }, [open]);

  const q = s ? nextQuestion(s.questions) : null;

  async function send(answer: string) {
    if (!s || !q) return;
    const problem = answerProblem(q, answer);
    if (problem) return setError(problem);
    setBusy(true); setError('');
    try {
      await answerStep(s.session, q.key, answer.trim());
      setValue('');
      setS(await getStep(s.session));
    } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }
  async function finish() {
    if (!s || !claim) return setError('Say how you think it went.');
    setBusy(true); setError('');
    try { setResult(await finishStep(s.session, claim)); } catch (e) { setError(friendlyError(e)); } finally { setBusy(false); }
  }

  if (result) {
    return (
      <View style={styles.box}>
        <SectionTitle>{s?.title ?? 'Step'}: {OUTCOME_LABEL[result.outcome] ?? result.outcome}</SectionTitle>
        {result.outcome === 'passed' ? <Notice>Recorded as passed.</Notice> : <Notice tone="warning">Recorded as {OUTCOME_LABEL[result.outcome]?.toLowerCase()}. {result.outcome === 'failed' || result.outcome === 'inconclusive' ? 'A different officer must repeat this step.' : ''}</Notice>}
        {result.conflict ? <Notice tone="warning">The system result was stricter than your view, so it was kept and the technical admins were told.</Notice> : null}
        {result.reasons?.length ? result.reasons.map((r) => <Text key={r} style={styles.text}>• {r}</Text>) : null}
        {result.suggested_reason ? <Text style={styles.muted}>Suggested reason for the seller: {result.suggested_reason.replace(/_/g, ' ')}</Text> : null}
        <Button title="Done" onPress={() => onClose(true)} />
      </View>
    );
  }

  return (
    <View style={styles.box}>
      <SectionTitle>{s?.title ?? 'Starting…'}</SectionTitle>
      {error ? <Notice tone="error">{error}</Notice> : null}
      {!s ? <Button title={busy ? 'Opening…' : 'Try again'} variant="secondary" disabled={busy} onPress={open} /> : null}
      {s && s.questions.length > 0 ? (
        <>
          {s.intro ? <Text style={styles.muted}>{s.intro}</Text> : null}
          <Text style={styles.muted}>Question {Math.min(s.questions.filter((x) => x.answered).length + 1, s.questions.length)} of {s.questions.length}</Text>
          {q ? (
            <>
              <Text style={styles.prompt}>{q.prompt}</Text>
              {q.help ? <Text style={styles.muted}>{q.help}</Text> : null}
              {documentHint(q) ? <Notice tone="warning">{documentHint(q)}</Notice> : null}
              {q.kind === 'yes_no' ? (
                <View style={styles.chips}>
                  <Chip label="Yes" onPress={() => send('yes')} />
                  <Chip label="No" onPress={() => send('no')} />
                </View>
              ) : q.kind === 'choice' || q.kind === 'category' ? (
                <View style={styles.chips}>{(q.choices ?? []).map((c) => <Chip key={c.value} label={c.label} selected={value === c.value} onPress={() => send(c.value)} />)}</View>
              ) : (
                <>
                  <Field label={q.kind === 'date' ? 'Date (year-month-day)' : q.kind === 'number' ? 'Number' : 'Answer'} value={value} onChangeText={setValue}
                    keyboardType={q.kind === 'number' ? 'numeric' : 'default'} autoCapitalize="none" />
                  <Button title="Save answer" disabled={busy} onPress={() => send(value)} />
                </>
              )}
              <Text style={styles.muted}>Type what you were told or what you see. You cannot go back to change an answer.</Text>
            </>
          ) : (
            <>
              <Text style={styles.prompt}>All questions answered. How do you think it went?</Text>
              <View style={styles.chips}>{CLAIM_CHOICES.map((c) => <Chip key={c.key} label={c.label} selected={claim === c.key} onPress={() => setClaim(c.key)} />)}</View>
              <Text style={styles.muted}>The system works out the result itself. Your view can only make it stricter.</Text>
              <Button title="Finish step" disabled={busy} onPress={finish} />
            </>
          )}
          <Button title="Close for now" variant="secondary" onPress={() => onClose(false)} />
        </>
      ) : null}
    </View>
  );
}

const styles = StyleSheet.create({
  box: { gap: spacing.sm, padding: spacing.md, borderRadius: radius.sm, backgroundColor: colors.background, borderWidth: 1, borderColor: colors.border },
  prompt: { fontSize: 16, fontWeight: '600', color: colors.text },
  text: { fontSize: 14, color: colors.text },
  muted: { fontSize: 13, color: colors.muted },
  chips: { flexDirection: 'row', flexWrap: 'wrap', gap: spacing.sm },
});
