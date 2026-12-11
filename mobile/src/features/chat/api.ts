import { supabase } from '../../lib/supabase';
import { toReactions, type Presence, type Reaction } from '../../domain/chatPresence';
import { refreshUnread } from './unread';

export type Message = {
  id: string;
  conversationId: string;
  senderId: string;
  body: string;
  createdAt: string;
  deliveredAt: string | null;
  readAt: string | null;
  deleted: boolean;
  reactions: Reaction[];
  replyTo: string | null;
  replyBody: string | null;
  replySender: string | null;
};

export type ConversationSummary = {
  id: string;
  listingTitle: string;
  otherName: string;
  lastMessageAt: string | null;
  lastBody: string | null;
  lastSender: string | null;
  partnerOnline: boolean;
};

type RawMessage = {
  id: string;
  conversation_id: string;
  sender_id: string;
  body: string;
  created_at: string;
  delivered_at?: string | null;
  read_at?: string | null;
  deleted_at?: string | null;
};

export function toMessage(row: RawMessage): Message {
  return {
    id: row.id,
    conversationId: row.conversation_id,
    senderId: row.sender_id,
    body: row.body,
    createdAt: row.created_at,
    deliveredAt: row.delivered_at ?? null,
    readAt: row.read_at ?? null,
    deleted: !!row.deleted_at,
    reactions: [],
    replyTo: null,
    replyBody: null,
    replySender: null,
  };
}

export async function startConversation(listingId: string): Promise<string> {
  const { data, error } = await supabase.rpc('start_conversation', { p_listing_id: listingId });
  if (error) throw error;
  return data as string;
}

export async function listConversations(userId: string): Promise<ConversationSummary[]> {
  const { data, error } = await supabase
    .from('conversations')
    .select(
      `id, last_message_at, buyer_id,
       listing:listings(title),
       buyer:profiles!conversations_buyer_id_fkey(display_name),
       seller:profiles!conversations_seller_id_fkey(display_name)`,
    )
    .order('last_message_at', { ascending: false, nullsFirst: false });
  if (error) throw error;

  const rows = data as unknown as {
    id: string;
    last_message_at: string | null;
    buyer_id: string;
    listing: { title: string } | null;
    buyer: { display_name: string } | null;
    seller: { display_name: string } | null;
  }[];

  // The last message and the online dot come from one extra call; if it fails the list still works without them.
  const { data: sums } = await supabase.rpc('chat_list_summaries');
  const byId = new Map(
    ((sums ?? []) as { conversation_id: string; last_body: string | null; last_sender: string | null; partner_online: boolean }[]).map((x) => [x.conversation_id, x]),
  );

  return rows.map((r) => ({
    id: r.id,
    listingTitle: r.listing?.title ?? 'Listing',
    otherName: (r.buyer_id === userId ? r.seller?.display_name : r.buyer?.display_name) ?? 'Member',
    lastMessageAt: r.last_message_at,
    lastBody: byId.get(r.id)?.last_body ?? null,
    lastSender: byId.get(r.id)?.last_sender ?? null,
    partnerOnline: byId.get(r.id)?.partner_online === true,
  }));
}

// The newest 500 messages of a chat, with delivery times, reactions and "deleted" marks. Messages you deleted for yourself are left out.
export async function loadMessages(conversationId: string): Promise<Message[]> {
  const { data, error } = await supabase.rpc('chat_messages', { p_conversation: conversationId });
  if (error) throw error;
  type Row = RawMessage & { deleted: boolean; reactions: unknown; reply_to: string | null; reply_body: string | null; reply_sender: string | null };
  return ((data ?? []) as Row[]).map((r) => ({
    ...toMessage({ ...r, conversation_id: conversationId }),
    deleted: r.deleted === true,
    reactions: toReactions(r.reactions),
    replyTo: r.reply_to ?? null,
    replyBody: r.reply_body ?? null,
    replySender: r.reply_sender ?? null,
  }));
}

export async function sendMessage(conversationId: string, body: string, replyTo?: string | null): Promise<void> {
  const { error } = await supabase
    .from('messages')
    .insert({ conversation_id: conversationId, body: body.trim(), ...(replyTo ? { reply_to: replyTo } : {}) });
  if (error) throw error;
}

export async function markRead(conversationId: string): Promise<void> {
  await supabase.rpc('chat_mark_read', { p_conversation: conversationId });
  void refreshUnread(); // the badge drops as soon as the messages are read
}

export async function partnerPresence(conversationId: string): Promise<Presence> {
  const { data, error } = await supabase.rpc('chat_partner_presence', { p_conversation: conversationId });
  if (error) throw error;
  const row = (Array.isArray(data) ? data[0] : data) as { visible?: boolean; online?: boolean; last_seen_at?: string | null } | null;
  return { visible: row?.visible === true, online: row?.online === true, lastSeenAt: row?.last_seen_at ?? null };
}

export async function deleteMessage(messageId: string, everyone: boolean): Promise<void> {
  const { error } = await supabase.rpc('chat_delete_message', { p_message: messageId, p_everyone: everyone });
  if (error) throw error;
}

export async function reactToMessage(messageId: string, emoji: string | null): Promise<void> {
  const { error } = await supabase.rpc('chat_react', { p_message: messageId, p_emoji: emoji });
  if (error) throw error;
}

export async function fetchPresenceHidden(): Promise<boolean> {
  const { data, error } = await supabase.rpc('presence_is_hidden');
  if (error) throw error;
  return data === true;
}

export async function setPresenceHidden(hidden: boolean): Promise<void> {
  const { error } = await supabase.rpc('presence_set_hidden', { p_hidden: hidden });
  if (error) throw error;
}

export async function conversationInfo(conversationId: string, userId: string) {
  const { data, error } = await supabase
    .from('conversations')
    .select('buyer_id, seller_id, listing:listings(title)')
    .eq('id', conversationId)
    .single();
  if (error) throw error;
  const row = data as unknown as { buyer_id: string; seller_id: string; listing: { title: string } | null };
  return {
    otherUserId: row.buyer_id === userId ? row.seller_id : row.buyer_id,
    listingTitle: row.listing?.title ?? 'Listing',
  };
}

export async function sendTyping(conversationId: string): Promise<void> {
  await supabase.rpc('chat_set_typing', { p_conversation: conversationId }); // a missed signal is harmless
}
