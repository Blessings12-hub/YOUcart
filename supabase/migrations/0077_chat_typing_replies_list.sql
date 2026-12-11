-- 0077: chat follow-ups.
--  * "typing…": the app tells the server (at most every 3 seconds) that you are typing; the other person's app gets it
--    through realtime. Nothing is kept except the latest time per person per chat.
--  * Replies: a message can quote another message from the same chat.
--  * Messages list: last message, its time and whether the other person is online, in one call.

alter table public.messages add column reply_to uuid references public.messages (id) on delete set null;
create index messages_reply_to_idx on public.messages (reply_to) where reply_to is not null;
grant insert (reply_to) on public.messages to authenticated;

-- A reply can only quote a message from the same chat.
create or replace function public.messages_before_insert()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  other uuid;
begin
  perform public.enforce_rate_limit('message', 60, 10);
  if new.reply_to is not null and not exists (
    select 1 from public.messages q where q.id = new.reply_to and q.conversation_id = new.conversation_id
  ) then
    new.reply_to := null;
  end if;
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

create table public.chat_typing (
  conversation_id uuid not null references public.conversations (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  typed_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);
create index chat_typing_user_idx on public.chat_typing (user_id);
alter table public.chat_typing enable row level security;
revoke all on public.chat_typing from public, anon, authenticated;
grant select on public.chat_typing to authenticated;
create policy chat_typing_read on public.chat_typing
  for select to authenticated using (public.is_conversation_member(conversation_id));

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table public.chat_typing;
  end if;
end;
$$;

create function public.chat_set_typing(p_conversation uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null or not public.is_conversation_member(p_conversation) then
    raise exception 'You are not part of this chat.' using errcode = '42501';
  end if;
  if public.conversation_is_blocked(p_conversation)
     or coalesce((select p.hidden from public.user_presence p where p.user_id = uid), false) then
    return; -- blocked chats and people who hide their activity send no typing signal
  end if;
  insert into public.chat_typing (conversation_id, user_id, typed_at) values (p_conversation, uid, now())
    on conflict (conversation_id, user_id) do update set typed_at = excluded.typed_at;
end $$;

-- chat_messages now also returns the quoted message (cut to 120 characters).
drop function public.chat_messages(uuid);
create function public.chat_messages(p_conversation uuid)
returns table (
  id uuid, sender_id uuid, body text, created_at timestamptz,
  delivered_at timestamptz, read_at timestamptz, deleted boolean, reactions jsonb,
  reply_to uuid, reply_body text, reply_sender uuid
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
    select t.id, t.sender_id, t.body, t.created_at, t.delivered_at, t.read_at, t.deleted, t.reactions,
           t.reply_to, t.reply_body, t.reply_sender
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
             ), '[]'::jsonb) end as reactions,
             q.id as reply_to,
             case when q.id is null then null
                  when q.deleted_at is not null then 'This message was deleted'
                  else left(q.body, 120) end as reply_body,
             q.sender_id as reply_sender,
             m.created_at as sort_at
        from public.messages m
        left join public.messages q on q.id = m.reply_to and q.conversation_id = m.conversation_id
       where m.conversation_id = p_conversation
         and not exists (select 1 from public.message_hidden h where h.message_id = m.id and h.user_id = uid)
       order by m.created_at desc
       limit 500
    ) t
    order by t.sort_at asc;
end $$;

-- The Messages list: one row per chat I am in.
create function public.chat_list_summaries()
returns table (conversation_id uuid, last_body text, last_sender uuid, last_at timestamptz, partner_online boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  mine_hidden boolean;
begin
  if uid is null then
    raise exception 'Please sign in.' using errcode = '28000';
  end if;
  select coalesce((select p.hidden from public.user_presence p where p.user_id = uid), false) into mine_hidden;
  return query
    select c.id,
           case when lm.id is null then null
                when lm.deleted_at is not null then 'This message was deleted'
                else left(lm.body, 120) end,
           lm.sender_id, lm.created_at,
           (not mine_hidden and not public.users_blocked(c.buyer_id, c.seller_id)
              and coalesce(pp.hidden = false and pp.last_seen_at > now() - interval '90 seconds', false))
      from public.conversations c
      left join lateral (
        select m.id, m.body, m.sender_id, m.created_at, m.deleted_at
          from public.messages m
         where m.conversation_id = c.id
           and not exists (select 1 from public.message_hidden h where h.message_id = m.id and h.user_id = uid)
         order by m.created_at desc limit 1
      ) lm on true
      left join public.user_presence pp
        on pp.user_id = case when uid = c.buyer_id then c.seller_id else c.buyer_id end
     where c.buyer_id = uid or c.seller_id = uid or public.is_business_member(c.business_id);
end $$;

revoke all on function public.chat_set_typing(uuid), public.chat_messages(uuid), public.chat_list_summaries() from public, anon;
grant execute on function public.chat_set_typing(uuid), public.chat_messages(uuid), public.chat_list_summaries() to authenticated;

-- The moderator function from 0076 returns whole message rows, so it must list the new reply_to column too.
create or replace function public.staff_read_reported_conversation(p_report_id uuid)
returns setof public.messages
language plpgsql security definer set search_path = ''
as $$
declare
  r public.reports;
  conv uuid;
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;

  select * into r from public.reports where id = p_report_id and target_type = 'message';
  if not found then
    raise exception 'That report is not about a message.' using errcode = 'no_data_found';
  end if;

  select conversation_id into conv from public.messages where id = r.target_id;
  if conv is null then
    raise exception 'Message not found.' using errcode = 'no_data_found';
  end if;

  perform public.write_audit('conversation.read_for_report', 'conversation', conv::text,
    jsonb_build_object('report_id', p_report_id));

  return query
    select m.id, m.conversation_id, m.sender_id, coalesce(a.body, m.body), m.read_at, m.created_at,
           m.delivered_at, m.deleted_at, m.deleted_by, m.reacted_at, m.reply_to
      from public.messages m
      left join public.deleted_message_archive a on a.message_id = m.id
     where m.conversation_id = conv
     order by m.created_at;
end;
$$;
