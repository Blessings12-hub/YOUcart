-- Support chat pieces (migration 0066): support phone numbers, AI helper switch and limit, notification links.
-- Run against a local or staging database, never production.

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


insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'buyer@example.test',  '{"display_name":"Buyer Bwalya"}', now()),
  ('00000000-0000-0000-0000-00000000000e', 'support@example.test', '{"display_name":"Support Sue"}', now()),
  ('00000000-0000-0000-0000-000000000001', 'mod@example.test',    '{"display_name":"Moderator Mo"}', now()),
  ('00000000-0000-0000-0000-0000000000f2', 'tech@example.test',   '{"display_name":"Tech Tendai"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-00000000000e', 'support'),
  ('00000000-0000-0000-0000-000000000001', 'moderator'),
  ('00000000-0000-0000-0000-0000000000f2', 'tech_admin');

create function zm_test.fresh_listing(p_title text) returns uuid
language plpgsql as $$
declare
  new_id uuid;
begin
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select '00000000-0000-0000-0000-00000000000a', c.id, l.id, p_title, 'Test item', 500, 'used_good', 'draft', 'pending'
    from public.categories c, public.locations l
   where c.slug = 'electronics' and l.area = 'Kabulonga'
  returning id into new_id;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  update public.listings set moderation_status = 'approved' where id = new_id;
  return new_id;
end $$;
create temp table zm_ids (name text primary key, id uuid);
grant all on zm_ids to anon, authenticated, service_role;
create function zm_test.audits(p_action text) returns bigint language sql security definer as $$
  select count(*) from public.audit_logs where action = p_action;
$$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

\set S '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set SUP '00000000-0000-0000-0000-00000000000e'
\set M1 '00000000-0000-0000-0000-000000000001'
\set TECH '00000000-0000-0000-0000-0000000000f2'

-- 1. Support numbers
select zm_test.act_as_guest();
select zm_test.expect_error($$select * from public.support_contacts_list()$$, 'guests cannot read the numbers');
select zm_test.act_as(:'B');
select zm_test.expect_equal((select count(*)::text from public.support_contacts_list()), '0', 'no numbers yet');
select zm_test.expect_error($$select public.support_contact_save(null, 'Customer support', '+260 97 1234567', 'Mon-Fri 8-17', 10, true)$$, 'users cannot save numbers');
select zm_test.expect_error($$select * from public.support_contacts_staff()$$, 'users cannot list all numbers');
select zm_test.expect_error($$select * from public.support_contacts$$, 'table is closed');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error($$select public.support_contact_save(null, 'Customer support', '+260 97 1234567', null, 10, true)$$, 'moderators cannot save numbers');
select zm_test.act_as(:'SUP', 'aal1');
select zm_test.expect_error($$select public.support_contact_save(null, 'Customer support', '+260 97 1234567', null, 10, true)$$, 'staff need two-factor');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error($$select public.support_contact_save(null, 'X', '+260 97 1234567', null, 10, true)$$, 'a name is needed');
select zm_test.expect_error($$select public.support_contact_save(null, 'Customer support', 'call me', null, 10, true)$$, 'a real number is needed');
select zm_test.expect_error($$select public.support_contact_save(null, 'Customer support', '+260 97 123; drop table', null, 10, true)$$, 'no odd characters');
insert into zm_ids select 'n1', public.support_contact_save(null, 'Customer support', '+260 97 1234567', 'Mon-Fri 8-17', 10, true);
insert into zm_ids select 'n2', public.support_contact_save(null, 'Safety line', '0971234568', null, 20, false);
select public.support_contact_save((select id from zm_ids where name='n1'), 'Customer support', '+260 97 7654321', 'Mon-Sat 8-17', 10, true);
select zm_test.expect_error($$select public.support_contact_save(gen_random_uuid(), 'Customer support', '+260 97 7654321', null, 10, true)$$, 'unknown number');
select zm_test.expect_equal((select count(*)::text from public.support_contacts_staff()), '2', 'staff see switched-off numbers too');
select zm_test.expect_equal(zm_test.audits('support_contact.saved')::text, '3', 'saves are audited');
select zm_test.act_as(:'B');
select zm_test.expect_equal((select count(*)::text from public.support_contacts_list()), '1', 'users see only active numbers');
select zm_test.expect_equal((select phone from public.support_contacts_list()), '+260 97 7654321', 'the saved number shows');
select zm_test.act_as(:'TECH', 'aal2');
select public.support_contact_delete((select id from zm_ids where name='n2'));
select zm_test.expect_error($$select public.support_contact_delete(gen_random_uuid())$$, 'unknown delete');
do $$ begin
  for i in 1..7 loop perform public.support_contact_save(null, 'Line ' || i, '+260 97 000000' || i, null, 100, true); end loop;
end $$;
select zm_test.expect_error($$select public.support_contact_save(null, 'One too many', '+260 97 1111111', null, 100, true)$$, 'at most 8 numbers');

-- 2. The AI helper switch and limit
select zm_test.act_as(:'B');
select zm_test.expect_equal(public.assistant_status() ->> 'enabled', 'true', 'helper starts on');
select zm_test.expect_error($$select public.assistant_set(false, 'because I can')$$, 'users cannot switch it');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error($$select public.assistant_set(false, 'because I can')$$, 'support cannot switch it');
select zm_test.act_as(:'TECH', 'aal2');
select zm_test.expect_error($$select public.assistant_set(false, 'no')$$, 'a reason is needed');
select zm_test.act_as(:'B');
select public.assistant_check();
select zm_test.act_as(:'TECH', 'aal2');
select public.assistant_set(false, 'Testing the switch');
select zm_test.act_as(:'B');
select zm_test.expect_error($$select public.assistant_check()$$, 'off means off');
select zm_test.expect_equal(public.assistant_status() ->> 'enabled', 'false', 'status shows off');
select zm_test.act_as(:'TECH', 'aal2');
select public.assistant_set(true, 'Back on after testing');
select zm_test.expect_equal(zm_test.audits('assistant.set')::text, '2', 'switching is audited');
select zm_test.act_as(:'B');
do $$ begin
  for i in 1..39 loop perform public.assistant_check(); end loop;
end $$;
select zm_test.expect_error($$select public.assistant_check()$$, 'the 41st use in an hour is refused');
select zm_test.act_as_guest();
select zm_test.expect_error($$select public.assistant_check()$$, 'guests cannot use it');

-- 3. Notification links
select zm_test.act_as_admin();
insert into zm_ids values ('l1', zm_test.fresh_listing('Samsung A14'));
update public.listings set moderation_status = 'rejected' where id = (select id from zm_ids where name='l1');
select zm_test.expect_equal((select link from public.notifications where user_id = :'S' and type = 'listing.rejected' order by created_at desc limit 1),
  '/selling/listing/' || (select id from zm_ids where name='l1'), 'a rejected listing opens that listing');
insert into public.appeals (user_id, target_type, target_id, message) values (:'B', 'listing', (select id from zm_ids where name='l1'), 'Please look again at this decision, thank you.');
update public.appeals set status = 'upheld' where user_id = :'B';
select zm_test.expect_equal((select link from public.notifications where user_id = :'B' and type = 'appeal.reviewed' limit 1), '/account/cases', 'an appeal result opens my cases');

select zm_test.act_as_admin();
select 'Support chat checks passed' as result;
rollback;
