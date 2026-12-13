import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { useCallback, useEffect, useRef, useState } from 'react';
import { FlatList, KeyboardAvoidingView, Modal, Platform, Pressable, StyleSheet, Text, TextInput, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';

import { useAuth } from '../../src/auth/AuthProvider';
import { Notice } from '../../src/components/ui';
import {
  canDeleteForEveryone,
  clockTime,
  infoLines,
  nextReaction,
  presenceLabel,
  REACTION_EMOJIS,
  TYPING_SEND_EVERY_MS,
  TYPING_SHOW_MS,
  tickText,
  ticksFor,
  type Presence,
} from '../../src/domain/chatPresence';
import {
  conversationInfo,
  deleteMessage,
  loadMessages,
  markRead,
  partnerPresence,
  reactToMessage,
  sendMessage,
  sendTyping,
  type Message,
} from '../../src/features/chat/api';
import { blockUser } from '../../src/features/reports/api';
import { friendlyError } from '../../src/lib/errors';
import { supabase } from '../../src/lib/supabase';
import { colors, radius, spacing } from '../../src/theme';
import { showAlert } from '../../src/lib/dialog';

export default function ChatScreen() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const router = useRouter();
  const { userId } = useAuth();

  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState('');
  const [title, setTitle] = useState('Chat');
  const [otherUserId, setOtherUserId] = useState<string | null>(null);
  const [error, setError] = useState('');
  const [sending, setSending] = useState(false);
  const [presence, setPresence] = useState<Presence | null>(null);
  const [selected, setSelected] = useState<Message | null>(null);
  const [showInfo, setShowInfo] = useState(false);
  const [typing, setTyping] = useState(false);
  const [replyTo, setReplyTo] = useState<Message | null>(null);
  const typingTimer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const lastTypingSent = useRef(0);
  const scrolledFor = useRef(0);
  const listRef = useRef<FlatList<Message>>(null);

  const refresh = useCallback(async () => {
    if (!id || !userId) return;
    try {
      const latest = await loadMessages(id);
      setMessages(latest);
      if (latest.some((m) => m.senderId !== userId && !m.readAt)) void markRead(id);
    } catch (e) {
      setError(friendlyError(e));
    }
  }, [id, userId]);

  const refreshPresence = useCallback(async () => {
    if (!id) return;
    try {
      setPresence(await partnerPresence(id));
    } catch {
      setPresence(null); // the line under the title is a nicety; a failed check just hides it
    }
  }, [id]);

  useEffect(() => {
    if (!id || !userId) return;
    let active = true;

    (async () => {
      try {
        const info = await conversationInfo(id, userId);
        if (!active) return;
        setTitle(info.listingTitle);
        setOtherUserId(info.otherUserId);
        await refresh();
        await refreshPresence();
      } catch (e) {
        if (active) setError(friendlyError(e));
      }
    })();

    // New messages, ticks, reactions and deletions arrive through realtime; row level security decides who receives them.
    // Every event simply reloads the chat, so what is on screen is always what the server holds.
    let pending: ReturnType<typeof setTimeout> | undefined;
    const reload = () => {
      if (pending) clearTimeout(pending);
      pending = setTimeout(() => { void refresh(); }, 150);
    };
    const channel = supabase
      .channel(`conversation:${id}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages', filter: `conversation_id=eq.${id}` }, () => {
        setTyping(false); // a new message means they stopped typing
        reload();
      })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'chat_typing', filter: `conversation_id=eq.${id}` }, (payload) => {
        const row = payload.new as { user_id?: string } | undefined;
        if (!row?.user_id || row.user_id === userId) return;
        setTyping(true);
        if (typingTimer.current) clearTimeout(typingTimer.current);
        typingTimer.current = setTimeout(() => setTyping(false), TYPING_SHOW_MS);
      })
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'messages', filter: `conversation_id=eq.${id}` }, reload)
      .subscribe();

    // A quick check every few seconds as a safety net (realtime can drop on a weak connection) and to keep "online" fresh.
    const timer = setInterval(() => { void refresh(); void refreshPresence(); }, 4_000);

    return () => {
      active = false;
      if (pending) clearTimeout(pending);
      if (typingTimer.current) clearTimeout(typingTimer.current);
      clearInterval(timer);
      supabase.removeChannel(channel);
    };
  }, [id, userId, refresh, refreshPresence]);

  async function send() {
    const body = draft.trim();
    if (!body || !id) return;
    setSending(true);
    setError('');
    try {
      await sendMessage(id, body, replyTo?.id ?? null);
      setDraft('');
      setReplyTo(null);
      await refresh();
    } catch (e) {
      setError(friendlyError(e));
    } finally {
      setSending(false);
    }
  }

  function changeDraft(text: string) {
    setDraft(text);
    const now = Date.now();
    if (id && text.trim() && now - lastTypingSent.current >= TYPING_SEND_EVERY_MS) {
      lastTypingSent.current = now;
      void sendTyping(id);
    }
  }

  function startReply(message: Message) {
    closeMenu();
    setReplyTo(message);
  }

  function openMenu(message: Message) {
    setShowInfo(false);
    setSelected(message);
  }

  function closeMenu() {
    setSelected(null);
    setShowInfo(false);
  }

  function reportMessage(message: Message) {
    closeMenu();
    router.push({ pathname: '/report', params: { targetType: 'message', targetId: message.id } });
  }

  async function react(message: Message, emoji: string) {
    const current = message.reactions.find((r) => r.mine)?.emoji ?? null;
    closeMenu();
    try {
      await reactToMessage(message.id, nextReaction(current, emoji));
      await refresh();
    } catch (e) {
      setError(friendlyError(e));
    }
  }

  function confirmDelete(message: Message, everyone: boolean) {
    closeMenu();
    showAlert(
      everyone ? 'Delete for everyone?' : 'Delete for you?',
      everyone
        ? 'This message will be replaced with "This message was deleted" for both of you.'
        : 'It will disappear from your phone only. The other person still sees it.',
      [
        { text: 'Cancel', style: 'cancel' },
        {
          text: 'Delete',
          style: 'destructive',
          onPress: async () => {
            try {
              await deleteMessage(message.id, everyone);
              await refresh();
            } catch (e) {
              setError(friendlyError(e));
            }
          },
        },
      ],
    );
  }

  function confirmBlock() {
    if (!otherUserId) return;
    showAlert('Block this person?', 'You will no longer be able to message each other.', [
      { text: 'Cancel', style: 'cancel' },
      {
        text: 'Block',
        style: 'destructive',
        onPress: async () => {
          try {
            await blockUser(otherUserId);
            router.back();
          } catch (e) {
            setError(friendlyError(e));
          }
        },
      },
    ]);
  }

  return (
    <SafeAreaView style={styles.screen} edges={['bottom']}>
      <Stack.Screen
        options={{
          headerTitle: () => {
            const line = typing ? 'typing…' : presenceLabel(presence);
            const live = typing || presence?.online;
            return (
              <View>
                <Text numberOfLines={1} style={styles.headTitle}>{title}</Text>
                {line ? <Text numberOfLines={1} style={[styles.headSub, live && styles.headOnline]}>{line}</Text> : null}
              </View>
            );
          },
          headerRight: () => (
            <Pressable accessibilityRole="button" onPress={confirmBlock} hitSlop={8}>
              <Text style={{ color: colors.danger, fontWeight: '600' }}>Block</Text>
            </Pressable>
          ),
        }}
      />
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }} keyboardVerticalOffset={90}>
        {error ? (
          <View style={{ padding: spacing.md }}>
            <Notice tone="error">{error}</Notice>
          </View>
        ) : null}

        <FlatList
          ref={listRef}
          data={messages}
          keyExtractor={(m) => m.id}
          contentContainerStyle={styles.list}
          onContentSizeChange={() => {
            // Jump to the bottom only when a message was added, not when a reaction or tick changes the height.
            if (messages.length !== scrolledFor.current) {
              scrolledFor.current = messages.length;
              listRef.current?.scrollToEnd({ animated: true });
            }
          }}
          ListHeaderComponent={
            <Text style={styles.safety}>
              Keep the conversation here. Never send money before you have seen the item. Press and hold a message to react, delete or report it.
            </Text>
          }
          ListEmptyComponent={<Text style={styles.safety}>No messages yet. Say hello and ask about the item.</Text>}
          renderItem={({ item }) => {
            const mine = item.senderId === userId;
            const ticks = ticksFor(item);
            return (
              <View style={[styles.row, mine ? styles.rowMine : styles.rowTheirs]}>
                <Pressable
                  accessibilityHint="Press and hold for reactions, delete and more"
                  onLongPress={() => openMenu(item)}
                  style={[styles.bubble, mine ? styles.mine : styles.theirs]}
                >
                  {item.replyTo ? (
                    <View style={[styles.quote, mine ? styles.quoteMine : styles.quoteTheirs]}>
                      <Text style={mine ? styles.mineMeta : styles.theirsMeta} numberOfLines={1}>
                        {item.replySender === userId ? 'You' : 'Them'}
                      </Text>
                      <Text style={mine ? styles.mineText : styles.theirsText} numberOfLines={2}>{item.replyBody}</Text>
                    </View>
                  ) : null}
                  <Text style={[mine ? styles.mineText : styles.theirsText, item.deleted && styles.deletedText]}>{item.body}</Text>
                  <View style={styles.meta}>
                    <Text style={mine ? styles.mineMeta : styles.theirsMeta}>{clockTime(item.createdAt)}</Text>
                    {mine && !item.deleted ? (
                      <Text
                        accessibilityLabel={ticks === 'seen' ? 'Seen' : ticks === 'delivered' ? 'Delivered' : 'Sent'}
                        style={[styles.mineMeta, ticks === 'seen' && styles.seenTick]}
                      >
                        {tickText(ticks)}
                      </Text>
                    ) : null}
                  </View>
                </Pressable>
                {item.reactions.length > 0 ? (
                  <View style={[styles.reactions, mine ? styles.rowMine : styles.rowTheirs]}>
                    {item.reactions.map((r) => (
                      <Pressable
                        key={r.emoji}
                        accessibilityRole="button"
                        accessibilityLabel={`${r.emoji} ${r.count}${r.mine ? ', yours. Tap to remove' : ''}`}
                        onPress={() => void react(item, r.emoji)}
                        style={[styles.chip, r.mine && styles.chipMine]}
                      >
                        <Text style={styles.chipText}>{r.emoji}{r.count > 1 ? ` ${r.count}` : ''}</Text>
                      </Pressable>
                    ))}
                  </View>
                ) : null}
              </View>
            );
          }}
        />

        {replyTo ? (
          <View style={styles.replyBar}>
            <View style={{ flex: 1 }}>
              <Text style={styles.replyWho}>Replying to {replyTo.senderId === userId ? 'yourself' : 'them'}</Text>
              <Text style={styles.replyText} numberOfLines={1}>{replyTo.body}</Text>
            </View>
            <Pressable accessibilityRole="button" accessibilityLabel="Cancel reply" onPress={() => setReplyTo(null)} hitSlop={8}>
              <Text style={styles.replyX}>✕</Text>
            </Pressable>
          </View>
        ) : null}
        <View style={styles.composer}>
          <TextInput
            value={draft}
            onChangeText={changeDraft}
            placeholder="Write a message"
            placeholderTextColor={colors.muted}
            style={styles.input}
            multiline
            maxLength={2000}
          />
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Send message"
            onPress={send}
            disabled={sending || draft.trim().length === 0}
            style={[styles.send, (sending || draft.trim().length === 0) && { opacity: 0.5 }]}
          >
            <Text style={styles.sendText}>Send</Text>
          </Pressable>
        </View>
      </KeyboardAvoidingView>

      <Modal visible={!!selected} transparent animationType="fade" onRequestClose={closeMenu}>
        <Pressable style={styles.backdrop} onPress={closeMenu} accessibilityLabel="Close menu">
          <Pressable style={styles.sheet} onPress={() => undefined}>
            {selected ? (
              <>
                {!selected.deleted ? (
                  <View style={styles.emojiRow}>
                    {REACTION_EMOJIS.map((e) => {
                      const mineNow = selected.reactions.find((r) => r.mine)?.emoji === e;
                      return (
                        <Pressable
                          key={e}
                          accessibilityRole="button"
                          accessibilityLabel={`React ${e}`}
                          onPress={() => void react(selected, e)}
                          style={[styles.emojiBtn, mineNow && styles.chipMine]}
                        >
                          <Text style={styles.emoji}>{e}</Text>
                        </Pressable>
                      );
                    })}
                  </View>
                ) : null}
                {showInfo ? (
                  <View style={styles.infoBox}>
                    {infoLines(selected).map((l) => (
                      <View key={l.label} style={styles.infoLine}>
                        <Text style={styles.infoLabel}>{l.label}</Text>
                        <Text style={styles.infoValue}>{l.value}</Text>
                      </View>
                    ))}
                  </View>
                ) : null}
                {!selected.deleted ? <MenuItem label="Reply" onPress={() => startReply(selected)} /> : null}
                {selected.senderId === userId && !selected.deleted && !showInfo ? (
                  <MenuItem label="Message info" onPress={() => setShowInfo(true)} />
                ) : null}
                <MenuItem label="Delete for me" danger onPress={() => confirmDelete(selected, false)} />
                {canDeleteForEveryone(
                  { createdAt: selected.createdAt, mine: selected.senderId === userId, deleted: selected.deleted },
                  DELETE_EVERYONE_MINUTES,
                ) ? (
                  <MenuItem label="Delete for everyone" danger onPress={() => confirmDelete(selected, true)} />
                ) : null}
                {selected.senderId !== userId && !selected.deleted ? (
                  <MenuItem label="Report message" onPress={() => reportMessage(selected)} />
                ) : null}
                <MenuItem label="Cancel" onPress={closeMenu} />
              </>
            ) : null}
          </Pressable>
        </Pressable>
      </Modal>
    </SafeAreaView>
  );
}

// The server decides the real limit (a platform setting); this only decides whether to offer the button.
const DELETE_EVERYONE_MINUTES = 2880;

function MenuItem({ label, onPress, danger }: { label: string; onPress: () => void; danger?: boolean }) {
  return (
    <Pressable accessibilityRole="button" onPress={onPress} style={styles.menuItem}>
      <Text style={[styles.menuText, danger && { color: colors.danger }]}>{label}</Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  list: { padding: spacing.lg, gap: spacing.sm },
  safety: { textAlign: 'center', fontSize: 13, color: colors.muted, marginBottom: spacing.md },
  headTitle: { fontSize: 17, fontWeight: '700', color: colors.text },
  headSub: { fontSize: 12, color: colors.muted },
  headOnline: { color: '#1B7A3A', fontWeight: '600' },
  quote: { borderLeftWidth: 3, paddingLeft: 8, marginBottom: 4, borderRadius: 2 },
  quoteMine: { borderLeftColor: 'rgba(255,255,255,0.7)' },
  quoteTheirs: { borderLeftColor: colors.primary },
  replyBar: { flexDirection: 'row', alignItems: 'center', gap: spacing.sm, paddingHorizontal: spacing.md, paddingVertical: spacing.sm, backgroundColor: colors.primarySoft, borderTopWidth: 1, borderTopColor: colors.border },
  replyWho: { fontSize: 12, fontWeight: '700', color: colors.primaryDark },
  replyText: { fontSize: 14, color: colors.text },
  replyX: { fontSize: 18, color: colors.muted, paddingHorizontal: 6 },
  row: { gap: 4 },
  rowMine: { alignItems: 'flex-end' },
  rowTheirs: { alignItems: 'flex-start' },
  meta: { flexDirection: 'row', alignSelf: 'flex-end', gap: 6, marginTop: 2 },
  mineMeta: { fontSize: 12, color: 'rgba(255,255,255,0.8)' },
  theirsMeta: { fontSize: 12, color: colors.muted },
  seenTick: { color: '#BFE9FF', fontWeight: '700' },
  deletedText: { fontStyle: 'italic', opacity: 0.75 },
  reactions: { flexDirection: 'row', flexWrap: 'wrap', gap: 4 },
  chip: { paddingHorizontal: 8, paddingVertical: 3, borderRadius: 999, backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  chipMine: { backgroundColor: colors.primarySoft, borderColor: colors.primary },
  chipText: { fontSize: 14, color: colors.text },
  backdrop: { flex: 1, backgroundColor: 'rgba(0,0,0,0.4)', justifyContent: 'flex-end' },
  sheet: { backgroundColor: colors.surface, borderTopLeftRadius: 16, borderTopRightRadius: 16, padding: spacing.md, gap: spacing.xs },
  emojiRow: { flexDirection: 'row', justifyContent: 'space-around', paddingVertical: spacing.sm },
  emojiBtn: { width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center', borderWidth: 1, borderColor: 'transparent' },
  emoji: { fontSize: 26 },
  infoBox: { backgroundColor: colors.background, borderRadius: radius.md, padding: spacing.md, gap: spacing.xs },
  infoLine: { flexDirection: 'row', justifyContent: 'space-between' },
  infoLabel: { color: colors.muted, fontSize: 14 },
  infoValue: { color: colors.text, fontSize: 14, fontWeight: '600' },
  menuItem: { minHeight: 48, justifyContent: 'center', paddingHorizontal: spacing.sm },
  menuText: { fontSize: 16, color: colors.text, fontWeight: '600' },
  bubble: { maxWidth: '82%', paddingHorizontal: spacing.md, paddingVertical: spacing.sm, borderRadius: radius.md },
  mine: { alignSelf: 'flex-end', backgroundColor: colors.primary },
  theirs: { alignSelf: 'flex-start', backgroundColor: colors.surface, borderWidth: 1, borderColor: colors.border },
  mineText: { color: colors.onPrimary, fontSize: 16 },
  theirsText: { color: colors.text, fontSize: 16 },
  composer: {
    flexDirection: 'row',
    alignItems: 'flex-end',
    gap: spacing.sm,
    padding: spacing.md,
    borderTopWidth: 1,
    borderTopColor: colors.border,
    backgroundColor: colors.surface,
  },
  input: {
    flex: 1,
    maxHeight: 120,
    minHeight: 44,
    borderWidth: 1,
    borderColor: colors.border,
    borderRadius: radius.md,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.sm,
    fontSize: 16,
    color: colors.text,
  },
  send: { minHeight: 44, justifyContent: 'center', paddingHorizontal: spacing.lg, borderRadius: radius.md, backgroundColor: colors.primary },
  sendText: { color: colors.onPrimary, fontWeight: '600' },
});
