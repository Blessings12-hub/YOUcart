import { useRouter } from 'expo-router';
import { useEffect, useState } from 'react';
import { StyleSheet, Text, View } from 'react-native';

import { Bubble, ChatThread } from '../../src/components/ChatThread';
import { SupportNumbers } from '../../src/components/SupportNumbers';
import { Button, Notice } from '../../src/components/ui';
import { assistantPayload, assistantProblem, type ChatTurn } from '../../src/domain/supportChat';
import { askAssistant, assistantEnabled } from '../../src/features/support/api';
import { setHandoff } from '../../src/features/support/handoff';
import { friendlyError } from '../../src/lib/errors';
import { colors, spacing } from '../../src/theme';

const GREETING = 'Hi, I am the YOUcart Assistant. I am an AI, so I can make mistakes. I can explain how things work in the app. I cannot see your account or orders. What do you need help with?';

// Chat with the AI helper. When it is done, or cannot help, the support phone numbers and a button to message our team appear.
export default function Assistant() {
  const router = useRouter();
  const [bubbles, setBubbles] = useState<Bubble[]>([{ id: 'hi', mine: false, name: 'YOUcart Assistant (AI)', text: GREETING }]);
  const [turns, setTurns] = useState<ChatTurn[]>([]);
  const [text, setText] = useState('');
  const [busy, setBusy] = useState(false);
  const [finished, setFinished] = useState(false);
  const [error, setError] = useState('');
  const [off, setOff] = useState(false);

  useEffect(() => {
    assistantEnabled().then((on) => { if (!on) { setOff(true); setFinished(true); } }).catch(() => { /* the send will explain */ });
  }, []);

  async function send() {
    const problem = assistantProblem(text);
    if (problem) { setError(problem); return; }
    const mine = text.trim();
    const next: ChatTurn[] = [...turns, { role: 'user', content: mine }];
    setBubbles((b) => [...b, { id: `u${b.length}`, mine: true, name: 'You', text: mine }]);
    setTurns(next);
    setText('');
    setBusy(true);
    setError('');
    try {
      const r = await askAssistant(assistantPayload(next));
      setTurns([...next, { role: 'assistant', content: r.reply }]);
      setBubbles((b) => [...b, { id: `a${b.length}`, mine: false, name: 'YOUcart Assistant (AI)', text: r.reply }]);
      if (r.finished) setFinished(true);
    } catch (e) {
      setError(friendlyError(e));
      setFinished(true);
    } finally {
      setBusy(false);
    }
  }

  function toPerson() {
    const lines = turns.map((t) => `${t.role === 'user' ? 'Me' : 'Assistant'}: ${t.content}`).join('\n');
    if (lines) setHandoff(`I asked the helper first:\n${lines}\n\nI still need help with: `);
    router.push('/support/new');
  }

  return (
    <ChatThread
      bubbles={bubbles}
      header={<Notice>Never share your password, PIN or codes with anyone. We will never ask for them.</Notice>}
      footer={(
        <View style={styles.footer}>
          {off ? <Notice>The helper is switched off right now. You can message our team, or call.</Notice> : null}
          {error ? <Notice tone="error">{error}</Notice> : null}
          {busy ? <Text style={styles.hint}>Typing…</Text> : null}
          {finished || turns.length >= 2 ? (
            <>
              {finished ? <Text style={styles.hint}>If you still need help, a person can look at it.</Text> : null}
              <SupportNumbers />
              <Button title="Message our team" onPress={toPerson} />
            </>
          ) : null}
        </View>
      )}
      composer={finished ? undefined : { value: text, onChange: setText, onSend: send, busy, placeholder: 'Ask a question', maxLength: 600 }}
      closedNotice={finished ? 'This chat has ended. Message our team or call using the options above.' : undefined}
    />
  );
}

const styles = StyleSheet.create({
  footer: { gap: spacing.sm, marginTop: spacing.sm },
  hint: { fontSize: 13, color: colors.muted },
});
