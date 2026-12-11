-- Migration 0075: chat presence, delivered/seen, reactions and deleting messages.
begin;

create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;

create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;

create function zm_test.act_as_guest() returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function zm_test.act_as_admin() returns void
language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function zm_test.act_as_service() returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function zm_test.expect_error(p_sql text, p_what text) returns void
language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected an error but the statement worked: %', p_what;
exception
  when others then
    if sqlerrm like 'Expected an error but%' then
      raise;
    end if;
end $$;

create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void
language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null');
  end if;
end $$;

grant execute on all functions in schema zm_test to anon, authenticated, service_role;
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"display_name":"Anna"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"display_name":"Bwalya"}', now()),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test', '{"display_name":"Chanda"}', now());
\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'
\set CONV '88888888-8888-8888-8888-888888888888'
insert into public.locations (province, town, area) values ('Lusaka', 'Lusaka', 'Presence Area') on conflict do nothing;
insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status)
  select '99999999-9999-9999-9999-999999999999', :'B', c.id, l.id, 'Presence test item', 'A plain item', 10, 'new', 'draft'
    from public.categories c, public.locations l where c.slug = 'electronics' and l.area = 'Presence Area';
insert into public.conversations (id, listing_id, buyer_id, seller_id, last_message_at)
  values (:'CONV', '99999999-9999-9999-9999-999999999999', :'A', :'B', now());

-- B is offline: a message from A is not delivered yet.
select zm_test.act_as(:'A');
insert into public.messages (conversation_id, body) values (:'CONV', 'Hello');
select zm_test.expect_equal((select (delivered_at is null)::text from public.chat_messages(:'CONV') limit 1), 'true', 'not delivered while the seller is offline');
select zm_test.expect_equal((select visible::text from public.chat_partner_presence(:'CONV')), 'false', 'no presence known yet');

-- B opens the app: the message becomes delivered, and A can see B online.
select zm_test.act_as(:'B');
select public.presence_ping();
select zm_test.act_as(:'A');
select zm_test.expect_equal((select (delivered_at is not null)::text from public.chat_messages(:'CONV') limit 1), 'true', 'delivered once the seller pings');
select zm_test.expect_equal((select online::text from public.chat_partner_presence(:'CONV')), 'true', 'seller shows online');
select zm_test.expect_equal((select (read_at is null)::text from public.chat_messages(:'CONV') limit 1), 'true', 'not seen yet');

-- A message sent while B is online is delivered at once.
insert into public.messages (conversation_id, body) values (:'CONV', 'Are you there?');
select zm_test.expect_equal((select count(*)::text from public.chat_messages(:'CONV') where delivered_at is not null), '2', 'delivered at once when online');

-- B reads: seen.
select zm_test.act_as(:'B');
select public.chat_mark_read(:'CONV');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select count(*)::text from public.chat_messages(:'CONV') where read_at is not null), '2', 'seen after the seller opens the chat');

-- Last seen goes stale after 90 seconds.
select zm_test.act_as_admin();
update public.user_presence set last_seen_at = now() - interval '10 minutes' where user_id = :'B';
select zm_test.act_as(:'A');
select zm_test.expect_equal((select online::text from public.chat_partner_presence(:'CONV')), 'false', 'offline after a while');
select zm_test.expect_equal((select visible::text from public.chat_partner_presence(:'CONV')), 'true', 'last seen still shown');

-- Hiding is mutual.
select zm_test.act_as(:'B');
select public.presence_set_hidden(true);
select zm_test.act_as(:'A');
select zm_test.expect_equal((select visible::text from public.chat_partner_presence(:'CONV')), 'false', 'hidden person is not shown');
select zm_test.act_as(:'B');
select zm_test.expect_equal((select visible::text from public.chat_partner_presence(:'CONV')), 'false', 'a hidden person cannot see the other either');
select public.presence_set_hidden(false);

-- Outsiders and visitors are refused.
select zm_test.act_as(:'C');
select zm_test.expect_error($q$select * from public.chat_partner_presence('88888888-8888-8888-8888-888888888888')$q$, 'outsider presence');
select zm_test.expect_error($q$select * from public.chat_messages('88888888-8888-8888-8888-888888888888')$q$, 'outsider messages');
select zm_test.expect_error($q$select public.chat_mark_read('88888888-8888-8888-8888-888888888888')$q$, 'outsider mark read');
select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.presence_ping()$q$, 'visitor ping');
select zm_test.expect_error($q$select * from public.chat_messages('88888888-8888-8888-8888-888888888888')$q$, 'visitor messages');

-- Reactions: one per person, change, remove, outsiders refused.
select zm_test.act_as(:'B');
select public.chat_react((select id from public.chat_messages(:'CONV') limit 1), '❤️');
select public.chat_react((select id from public.chat_messages(:'CONV') limit 1), '😂');
select zm_test.expect_equal((select reactions::text from public.chat_messages(:'CONV') limit 1), '[{"mine": true, "count": 1, "emoji": "😂"}]', 'one reaction per person, changed');
select zm_test.expect_error($q$select public.chat_react((select id from public.chat_messages('88888888-8888-8888-8888-888888888888') limit 1), '💩')$q$, 'emoji not in the list');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select (reactions->0->>'mine') from public.chat_messages(:'CONV') limit 1), 'false', 'the other person sees it as not theirs');
select zm_test.act_as(:'C');
select zm_test.expect_error($q$select public.chat_react((select id from public.messages limit 1), '👍')$q$, 'outsider reaction');
select zm_test.act_as(:'B');
select public.chat_react((select id from public.chat_messages(:'CONV') limit 1), null);
select zm_test.expect_equal((select reactions::text from public.chat_messages(:'CONV') limit 1), '[]', 'reaction removed');

-- Delete for me only hides it for me.
select zm_test.act_as(:'B');
select public.chat_delete_message((select id from public.chat_messages(:'CONV') limit 1), false);
select zm_test.expect_equal((select count(*)::text from public.chat_messages(:'CONV')), '1', 'hidden for me');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select count(*)::text from public.chat_messages(:'CONV')), '2', 'still there for the other person');

-- Delete for everyone: sender only, text is masked, original kept for staff.
select zm_test.act_as(:'B');
select zm_test.expect_error($q$select public.chat_delete_message((select id from public.chat_messages('88888888-8888-8888-8888-888888888888') limit 1), true)$q$, 'only the sender may delete for everyone');
select zm_test.act_as(:'A');
select public.chat_delete_message((select id from public.chat_messages(:'CONV') where body = 'Hello'), true);
select zm_test.expect_equal((select body from public.chat_messages(:'CONV') where deleted), 'This message was deleted', 'text masked');
select zm_test.expect_error($q$select public.chat_react((select id from public.chat_messages('88888888-8888-8888-8888-888888888888') where deleted), '👍')$q$, 'cannot react to a deleted message');
select zm_test.act_as_admin();
select zm_test.expect_equal((select body from public.deleted_message_archive limit 1), 'Hello', 'original kept for staff');
select zm_test.act_as(:'A');
select zm_test.expect_error($q$select public.staff_deleted_message_text((select id from public.messages limit 1))$q$, 'ordinary people cannot read archived text');
select zm_test.expect_error($q$update public.messages set body = 'changed'$q$, 'direct body edits do nothing harmful') ;
-- too old to delete for everyone
select zm_test.act_as_admin();
update public.messages set created_at = now() - interval '30 days' where body = 'Are you there?';
select zm_test.act_as(:'A');
select zm_test.expect_error($q$select public.chat_delete_message((select id from public.chat_messages('88888888-8888-8888-8888-888888888888') where body = 'Are you there?'), true)$q$, 'too old');
-- Replies, typing and the Messages list (migration 0077).
select zm_test.act_as(:'A');
insert into public.messages (conversation_id, body, reply_to)
  select :'CONV', 'Replying', m.id from public.messages m where m.body = 'Are you there?';
select zm_test.expect_equal((select reply_body from public.chat_messages(:'CONV') where body = 'Replying'), 'Are you there?', 'the quote is returned');
select zm_test.act_as_admin();
insert into public.conversations (id, listing_id, buyer_id, seller_id, last_message_at)
  values ('88888888-8888-8888-8888-888888888889', '99999999-9999-9999-9999-999999999999', :'C', :'B', now());
insert into public.messages (id, conversation_id, sender_id, body)
  values ('77777777-7777-7777-7777-777777777777', '88888888-8888-8888-8888-888888888889', :'C', 'Other chat');
select zm_test.act_as(:'A');
insert into public.messages (conversation_id, body, reply_to) values (:'CONV', 'Sneaky', '77777777-7777-7777-7777-777777777777');
select zm_test.expect_equal((select (reply_to is null)::text from public.chat_messages(:'CONV') where body = 'Sneaky'), 'true', 'cannot quote a message from another chat');

select zm_test.act_as(:'B');
select public.chat_set_typing(:'CONV');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select count(*)::text from public.chat_typing where conversation_id = :'CONV' and user_id = :'B'), '1', 'typing is visible to the other person');
select zm_test.act_as(:'C');
select zm_test.expect_equal((select count(*)::text from public.chat_typing where conversation_id = :'CONV'), '0', 'outsiders see no typing');
select zm_test.expect_error($q$select public.chat_set_typing('88888888-8888-8888-8888-888888888888')$q$, 'outsider typing');
select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.chat_list_summaries()$q$, 'visitor list');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select count(*)::text from public.chat_list_summaries()), '1', 'one chat in my list');
select zm_test.expect_equal((select last_body from public.chat_list_summaries()), 'Sneaky', 'last message shown');
select zm_test.act_as(:'C');
select zm_test.expect_equal((select last_body from public.chat_list_summaries()), 'Other chat', 'each person sees only their own chats');

-- A moderator opening a reported conversation sees the original text of a message deleted for everyone.
select zm_test.act_as_admin();
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000d', 'mod@example.test', '{"display_name":"Moderator"}', now());
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-00000000000d', 'moderator');
insert into public.reports (reporter_id, target_type, target_id, reason)
  select :'B', 'message', m.id, 'harassment' from public.messages m where m.body = 'This message was deleted';
select zm_test.act_as('00000000-0000-0000-0000-00000000000d', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.staff_read_reported_conversation((select id from public.reports limit 1)) where body = 'Hello' and deleted_at is not null), '1', 'moderator sees the original text, marked deleted');
select zm_test.act_as(:'B');
select zm_test.expect_error($q$select * from public.staff_read_reported_conversation((select id from public.reports limit 1))$q$, 'ordinary people cannot open it');
rollback;
