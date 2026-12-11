-- 0075: chat presence, delivery/seen times, emoji reactions and deleting messages (buyer/seller chats).
--
--  * Presence: the app pings every ~45 seconds while open. "Online" = pinged in the last 90 seconds.
--    People can hide their own last seen / online (then they cannot see the other person's either).
--  * Ticks: a message is "delivered" when the other person's app is online (or the next time it opens),
--    and "seen" (read_at) when they open the chat. Both have a time.
--  * Reactions: one emoji per person per message, from a short list.
--  * Delete for me: hides the message for you only. Delete for everyone: the sender, within
--    chat.delete_everyone_minutes (default 2 days). The text is replaced for the chat but a copy is kept
--    for staff so a reported message can still be reviewed.
--  Support-ticket chats are not touched here on purpose (they are records).

insert into public.platform_settings (key, value, note) values
  ('chat.delete_everyone_minutes', '2880', 'How long after sending someone may delete a chat message for everyone (minutes).')
on conflict (key) do nothing;

alter table public.messages
  add column delivered_at timestamptz,
  add column deleted_at timestamptz,
  add column deleted_by uuid,
  add column reacted_at timestamptz;
create index messages_undelivered_idx on public.messages (conversation_id) where delivered_at is null;

create table public.user_presence (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  last_seen_at timestamptz not null default now(),
  hidden boolean not null default false
);
alter table public.user_presence enable row level security;
revoke all on public.user_presence from public, anon, authenticated;

create table public.message_reactions (
  message_id uuid not null references public.messages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  emoji text not null check (emoji in ('👍', '❤️', '😂', '😮', '😢', '🙏')),
  created_at timestamptz not null default now(),
  primary key (message_id, user_id)
);
create index message_reactions_user_idx on public.message_reactions (user_id);
create index message_reactions_conversation_idx on public.message_reactions (conversation_id);
alter table public.message_reactions enable row level security;
revoke all on public.message_reactions from public, anon, authenticated;

create table public.message_hidden (
  message_id uuid not null references public.messages (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  primary key (message_id, user_id)
);
create index message_hidden_user_idx on public.message_hidden (user_id);
alter table public.message_hidden enable row level security;
revoke all on public.message_hidden from public, anon, authenticated;

create table public.deleted_message_archive (
  message_id uuid primary key references public.messages (id) on delete cascade,
  body text not null,
  deleted_by uuid not null,
  deleted_at timestamptz not null default now()
);
alter table public.deleted_message_archive enable row level security;
revoke all on public.deleted_message_archive from public, anon, authenticated;

-- Triggers --------------------------------------------------------------------------------------------------------

create or replace function public.messages_before_insert()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  other uuid;
begin
  perform public.enforce_rate_limit('message', 60, 10);
  select case when new.sender_id = c.buyer_id then c.seller_id else c.buyer_id end into other
    from public.conversations c where c.id = new.conversation_id;
  if other is not null and exists (
    select 1 from public.user_presence p
    where p.user_id = other and p.last_seen_at > now() - interval '70 seconds'
  ) then
    new.delivered_at := now();
  end if;
  return new;
end;
$$;

-- Normal updates may only mark a message seen. The chat functions below switch on app.chat_edit for the other changes.
create or replace function public.messages_before_update()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if old.read_at is not null then
    new.read_at := old.read_at;
  end if;
  new.sender_id := old.sender_id;
  new.conversation_id := old.conversation_id;
  if coalesce(current_setting('app.chat_edit', true), '') <> '1' then
    new.body := old.body;
    new.delivered_at := old.delivered_at;
    new.deleted_at := old.deleted_at;
    new.deleted_by := old.deleted_by;
    new.reacted_at := old.reacted_at;
  end if;
  if new.read_at is not null and new.delivered_at is null then
    new.delivered_at := new.read_at;
  end if;
  return new;
end;
$$;

-- Presence --------------------------------------------------------------------------------------------------------

create function public.presence_ping() returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;
  insert into public.user_presence (user_id, last_seen_at) values (uid, now())
    on conflict (user_id) do update set last_seen_at = excluded.last_seen_at;
  perform set_config('app.chat_edit', '1', true);
  update public.messages m set delivered_at = now()
   where m.delivered_at is null and m.sender_id <> uid
     and m.conversation_id in (
       select c.id from public.conversations c
        where c.buyer_id = uid or c.seller_id = uid or public.is_business_member(c.business_id));
  perform set_config('app.chat_edit', '0', true);
end $$;

create function public.presence_set_hidden(p_hidden boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;
  insert into public.user_presence (user_id, hidden) values (uid, coalesce(p_hidden, false))
    on conflict (user_id) do update set hidden = excluded.hidden;
end $$;

create function public.presence_is_hidden() returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select p.hidden from public.user_presence p where p.user_id = (select auth.uid())), false);
$$;

create function public.chat_partner_presence(p_conversation uuid)
returns table (visible boolean, online boolean, last_seen_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  c public.conversations;
  other uuid;
  mine_hidden boolean;
  theirs public.user_presence;
begin
  if uid is null or not public.is_conversation_member(p_conversation) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  select * into c from public.conversations where id = p_conversation;
  other := case when uid = c.buyer_id then c.seller_id else c.buyer_id end;
  select coalesce((select p.hidden from public.user_presence p where p.user_id = uid), false) into mine_hidden;
  select * into theirs from public.user_presence p where p.user_id = other;
  if mine_hidden or theirs.user_id is null or theirs.hidden or public.users_blocked(c.buyer_id, c.seller_id) then
    return query select false, false, null::timestamptz;
  else
    return query select true, theirs.last_seen_at > now() - interval '90 seconds', theirs.last_seen_at;
  end if;
end $$;

-- Messages --------------------------------------------------------------------------------------------------------

create function public.chat_mark_read(p_conversation uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null or not public.is_conversation_member(p_conversation) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  update public.messages set read_at = now()
   where conversation_id = p_conversation and sender_id <> uid and read_at is null;
end $$;

create function public.chat_messages(p_conversation uuid)
returns table (
  id uuid, sender_id uuid, body text, created_at timestamptz,
  delivered_at timestamptz, read_at timestamptz, deleted boolean, reactions jsonb
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null or not public.is_conversation_member(p_conversation) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  return query
    select t.id, t.sender_id, t.body, t.created_at, t.delivered_at, t.read_at, t.deleted, t.reactions
    from (
      select m.id, m.sender_id,
             case when m.deleted_at is null then m.body else 'This message was deleted' end as body,
             m.created_at, m.delivered_at, m.read_at,
             (m.deleted_at is not null) as deleted,
             case when m.deleted_at is not null then '[]'::jsonb else coalesce((
               select jsonb_agg(jsonb_build_object('emoji', g.emoji, 'count', g.n, 'mine', g.mine) order by g.n desc, g.emoji)
               from (
                 select r.emoji, count(*)::int as n, bool_or(r.user_id = uid) as mine
                   from public.message_reactions r where r.message_id = m.id group by r.emoji
               ) g
             ), '[]'::jsonb) end as reactions
        from public.messages m
       where m.conversation_id = p_conversation
         and not exists (select 1 from public.message_hidden h where h.message_id = m.id and h.user_id = uid)
       order by m.created_at desc
       limit 500
    ) t
    order by t.created_at asc;
end $$;

create function public.chat_delete_message(p_message uuid, p_everyone boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  m public.messages;
  window_minutes integer := greatest(1, public.setting_numeric('chat.delete_everyone_minutes', 2880)::integer);
begin
  if uid is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;
  select * into m from public.messages where id = p_message;
  if m.id is null or not public.is_conversation_member(m.conversation_id) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  if coalesce(p_everyone, false) then
    if m.sender_id <> uid then
      raise exception 'You can only delete your own messages for everyone.' using errcode = '42501';
    end if;
    if m.deleted_at is not null then
      return;
    end if;
    if m.created_at < now() - make_interval(mins => window_minutes) then
      raise exception 'This message is too old to delete for everyone. You can still delete it for yourself.' using errcode = '22023';
    end if;
    insert into public.deleted_message_archive (message_id, body, deleted_by) values (m.id, m.body, uid)
      on conflict (message_id) do nothing;
    perform set_config('app.chat_edit', '1', true);
    update public.messages set body = 'This message was deleted', deleted_at = now(), deleted_by = uid, reacted_at = now()
     where id = m.id;
    perform set_config('app.chat_edit', '0', true);
    delete from public.message_reactions where message_id = m.id;
  else
    insert into public.message_hidden (message_id, user_id) values (m.id, uid) on conflict do nothing;
  end if;
end $$;

create function public.chat_react(p_message uuid, p_emoji text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  m public.messages;
begin
  if uid is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;
  select * into m from public.messages where id = p_message;
  if m.id is null or not public.is_conversation_member(m.conversation_id) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  if m.deleted_at is not null then
    raise exception 'This message was deleted.' using errcode = '22023';
  end if;
  if public.conversation_is_blocked(m.conversation_id) then
    raise exception 'You cannot react in this chat.' using errcode = '42501';
  end if;
  if p_emoji is null or p_emoji = '' then
    delete from public.message_reactions where message_id = m.id and user_id = uid;
  else
    perform public.enforce_rate_limit('reaction', 60, 10);
    insert into public.message_reactions (message_id, user_id, conversation_id, emoji)
      values (m.id, uid, m.conversation_id, p_emoji)
      on conflict (message_id, user_id) do update set emoji = excluded.emoji, created_at = now();
  end if;
  perform set_config('app.chat_edit', '1', true);
  update public.messages set reacted_at = now() where id = m.id;
  perform set_config('app.chat_edit', '0', true);
end $$;

-- Staff only: the original text of a message that was deleted for everyone (for reports).
create function public.staff_deleted_message_text(p_message uuid) returns text
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('moderator') or public.has_staff_role('support')) then
    raise exception 'Staff only.' using errcode = '42501';
  end if;
  return (select a.body from public.deleted_message_archive a where a.message_id = p_message);
end $$;

revoke all on function
  public.presence_ping(), public.presence_set_hidden(boolean), public.presence_is_hidden(),
  public.chat_partner_presence(uuid), public.chat_mark_read(uuid), public.chat_messages(uuid),
  public.chat_delete_message(uuid, boolean), public.chat_react(uuid, text), public.staff_deleted_message_text(uuid)
  from public, anon;
grant execute on function
  public.presence_ping(), public.presence_set_hidden(boolean), public.presence_is_hidden(),
  public.chat_partner_presence(uuid), public.chat_mark_read(uuid), public.chat_messages(uuid),
  public.chat_delete_message(uuid, boolean), public.chat_react(uuid, text), public.staff_deleted_message_text(uuid)
  to authenticated;
