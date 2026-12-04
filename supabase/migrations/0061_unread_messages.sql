-- How many messages are waiting to be read, per chat. The Messages tab shows the total; each chat row shows its own number.
-- Only the person's own chats are counted, and only messages written by the other person.
create function public.unread_message_counts()
returns table (conversation_id uuid, unread bigint)
language sql stable security definer set search_path = ''
as $$
  select m.conversation_id, count(*)::bigint
    from public.messages m
    join public.conversations c on c.id = m.conversation_id
   where m.read_at is null
     and m.sender_id <> (select auth.uid())
     and (c.buyer_id = (select auth.uid()) or c.seller_id = (select auth.uid()))
   group by m.conversation_id
$$;
revoke execute on function public.unread_message_counts() from public, anon, authenticated;
grant execute on function public.unread_message_counts() to authenticated;
