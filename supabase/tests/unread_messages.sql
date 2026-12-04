-- Migration 0061: unread message counts are per person and per chat, and never include your own messages or other people's chats.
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
insert into public.locations (province, town, area) values ('Lusaka', 'Lusaka', 'Unread Area') on conflict do nothing;
insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status)
  select '99999999-9999-9999-9999-999999999999', :'B', c.id, l.id, 'Unread test item', 'A plain item', 10, 'new', 'draft'
    from public.categories c, public.locations l where c.slug = 'electronics' and l.area = 'Unread Area';
insert into public.conversations (id, listing_id, buyer_id, seller_id, last_message_at)
  values ('88888888-8888-8888-8888-888888888888', '99999999-9999-9999-9999-999999999999', :'A', :'B', now());
insert into public.messages (conversation_id, sender_id, body) values
  ('88888888-8888-8888-8888-888888888888', :'B', 'Hello'),
  ('88888888-8888-8888-8888-888888888888', :'B', 'Still there?'),
  ('88888888-8888-8888-8888-888888888888', :'A', 'Yes');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select unread::text from public.unread_message_counts()), '2', 'the buyer has two unread messages from the seller');
select zm_test.act_as(:'B');
select zm_test.expect_equal((select unread::text from public.unread_message_counts()), '1', 'the seller has one unread message, their own are not counted');
select zm_test.act_as(:'C');
select zm_test.expect_equal((select count(*)::text from public.unread_message_counts()), '0', 'an outsider counts nothing');
select zm_test.act_as_guest();
select zm_test.expect_error($q$select * from public.unread_message_counts()$q$, 'visitors cannot ask');
select zm_test.act_as(:'A');
update public.messages set read_at = now() where conversation_id = '88888888-8888-8888-8888-888888888888' and sender_id <> :'A';
select zm_test.expect_equal((select count(*)::text from public.unread_message_counts()), '0', 'reading clears the count');
rollback;
