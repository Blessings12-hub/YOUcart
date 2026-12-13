import Ionicons from '@expo/vector-icons/Ionicons';
import { useRef, type ReactNode } from 'react';
import { ActivityIndicator, KeyboardAvoidingView, Linking, Platform, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';

import { splitPhoneNumbers, telHref } from '../domain/supportChat';
import { colors, radius, spacing } from '../theme';

export type Bubble = { id: string; mine: boolean; name: string; text: string; at?: string; internal?: boolean; system?: boolean };

export type ComposerProps = {
  value: string; onChange: (v: string) => void; onSend: () => void; busy?: boolean; placeholder?: string; maxLength?: number;
};

// One chat look for every support conversation: our assistant, a ticket, a case started by staff, and the staff side.
// Messages are bubbles (yours on the right), and the box to type in stays at the bottom above the keyboard.
export function ChatThread({
  bubbles, header, footer, composer, closedNotice,
}: { bubbles: Bubble[]; header?: ReactNode; footer?: ReactNode; composer?: ComposerProps; closedNotice?: string }) {
  const scroller = useRef<ScrollView>(null);
  const canSend = !!composer && composer.value.trim().length > 0 && !composer.busy;

  return (
    <KeyboardAvoidingView style={styles.screen} behavior={Platform.OS === 'ios' ? 'padding' : undefined} keyboardVerticalOffset={Platform.OS === 'ios' ? 90 : 0}>
      <ScrollView
        ref={scroller}
        style={styles.flex}
        contentContainerStyle={styles.content}
        keyboardShouldPersistTaps="handled"
        onContentSizeChange={() => scroller.current?.scrollToEnd({ animated: true })}
      >
        {header}
        {bubbles.map((b) => (
          <View key={b.id} style={[styles.row, b.mine ? styles.rowMine : styles.rowOther]}>
            <View style={[styles.bubble, b.mine ? styles.mine : styles.other, b.internal && styles.internal, b.system && styles.system]}>
              <Text style={styles.name}>{b.internal ? `Internal note · ${b.name}` : b.name}{b.at ? ` · ${b.at.slice(5, 16).replace('T', ' ')}` : ''}</Text>
              <Text style={styles.text} selectable>
                {splitPhoneNumbers(b.text).map((part, i) => (part.phone ? (
                  <Text key={i} style={styles.phone} accessibilityRole="link" onPress={() => { void Linking.openURL(telHref(part.phone!)); }}>{part.text}</Text>
                ) : part.text))}
              </Text>
            </View>
          </View>
        ))}
        {footer}
      </ScrollView>
      {composer ? (
        <View style={styles.composer}>
          <TextInput
            style={styles.input}
            value={composer.value}
            onChangeText={composer.onChange}
            placeholder={composer.placeholder ?? 'Write a message'}
            placeholderTextColor={colors.muted}
            multiline
            maxLength={composer.maxLength ?? 2000}
            accessibilityLabel="Message"
          />
          <Pressable accessibilityRole="button" accessibilityLabel="Send" disabled={!canSend} onPress={composer.onSend} style={[styles.send, !canSend && styles.sendOff]}>
            {composer.busy ? <ActivityIndicator color="#fff" /> : <Ionicons name="send" size={20} color="#fff" />}
          </Pressable>
        </View>
      ) : closedNotice ? (
        <View style={styles.closed}><Text style={styles.closedText}>{closedNotice}</Text></View>
      ) : null}
    </KeyboardAvoidingView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  flex: { flex: 1 },
  content: { padding: spacing.lg, gap: spacing.sm, flexGrow: 1 },
  row: { flexDirection: 'row' },
  rowMine: { justifyContent: 'flex-end' },
  rowOther: { justifyContent: 'flex-start' },
  bubble: { maxWidth: '86%', borderRadius: radius.md, paddingVertical: spacing.sm, paddingHorizontal: spacing.md, gap: 2 },
  mine: { backgroundColor: colors.primarySoft, borderBottomRightRadius: 4 },
  other: { backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border, borderBottomLeftRadius: 4 },
  internal: { backgroundColor: '#FFF6D6', borderColor: '#E6CF7A' },
  system: { backgroundColor: colors.background, borderStyle: 'dashed' },
  name: { fontSize: 12, color: colors.muted },
  text: { fontSize: 15, color: colors.text, lineHeight: 21 },
  phone: { color: colors.primary, fontWeight: '700', textDecorationLine: 'underline' },
  composer: { flexDirection: 'row', alignItems: 'flex-end', gap: spacing.sm, padding: spacing.sm, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
  input: { flex: 1, maxHeight: 120, minHeight: 44, borderWidth: 1, borderColor: colors.border, borderRadius: 22, paddingHorizontal: spacing.md, paddingVertical: 10, fontSize: 15, color: colors.text, backgroundColor: colors.background },
  send: { width: 44, height: 44, borderRadius: 22, alignItems: 'center', justifyContent: 'center', backgroundColor: colors.primary },
  sendOff: { opacity: 0.4 },
  closed: { padding: spacing.md, backgroundColor: colors.surface, borderTopWidth: 1, borderTopColor: colors.border },
  closedText: { textAlign: 'center', color: colors.muted, fontSize: 14 },
});
