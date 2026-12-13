-- Staff alerts (migration 0083): the right staff are told about new tickets, customer replies, reports and appeals,
-- and each alert opens the exact item. Run against a local or staging database, never production.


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



insert into auth.users (id, email, phone, raw_user_meta_data, email_confirmed_at, phone_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'seller@example.test', '+260971000001', '{"display_name":"Seller Sam"}', now(), now()),
  ('00000000-0000-0000-0000-00000000000b', 'buyer@example.test',  null,            '{"display_name":"Buyer Bwalya"}', now(), null),
  ('00000000-0000-0000-0000-00000000000c', 'third@example.test',  null,            '{"display_name":"Third Thandi"}', now(), null),
  ('00000000-0000-0000-0000-00000000000e', 'support@example.test', null,           '{"display_name":"Support Sue"}', now(), null),
  ('00000000-0000-0000-0000-000000000001', 'mod@example.test',    null,            '{"display_name":"Moderator Mo"}', now(), null),
  ('00000000-0000-0000-0000-00000000000d', 'manager@example.test', null,           '{"display_name":"Manager Mwila"}', now(), null),
  ('00000000-0000-0000-0000-00000000000f', 'staff@example.test',   null,           '{"display_name":"Staff Sipho"}', now(), null),
  ('00000000-0000-0000-0000-0000000000f1', 'fin1@example.test',    null,           '{"display_name":"Finance One"}', now(), null),
  ('00000000-0000-0000-0000-0000000000f2', 'fin2@example.test',    null,           '{"display_name":"Finance Two"}', now(), null);
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-00000000000e', 'support'),
  ('00000000-0000-0000-0000-000000000001', 'moderator'),
  ('00000000-0000-0000-0000-0000000000f1', 'finance'),
  ('00000000-0000-0000-0000-0000000000f2', 'finance'),
  ('00000000-0000-0000-0000-0000000000f1', 'support'),
  ('00000000-0000-0000-0000-0000000000f2', 'tech_admin');
insert into public.businesses (id, owner_id, name, slug) values
  ('20000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000a', 'Sam Shop', 'sam-shop');
insert into public.business_members (business_id, user_id, role) values
  ('20000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000d', 'manager'),
  ('20000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000f', 'staff');

-- Listings are written directly (the posting flow is covered by trust_flows.sql).
create function zm_test.fresh_listing(p_price numeric default 500, p_business uuid default null) returns uuid
language plpgsql as $$
declare
  new_id uuid;
begin
  insert into public.listings (seller_id, business_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select '00000000-0000-0000-0000-00000000000a', p_business, c.id, l.id,
         'Item ' || substr(gen_random_uuid()::text, 1, 8), 'Test item', p_price, 'used_good', 'draft', 'pending'
    from public.categories c, public.locations l
   where c.slug = 'electronics' and l.area = 'Kabulonga'
  returning id into new_id;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  update public.listings set moderation_status = 'approved' where id = new_id;
  return new_id;
end $$;



create function zm_test.count_for(p_user uuid, p_type text default null) returns text language sql as $$
  select count(*)::text from public.notifications where user_id = p_user and (p_type is null or type = p_type);
$$;
create function zm_test.did() returns bigint language sql security definer as $$
  select id from public.notification_deliveries order by id desc limit 1;
$$;
create temp table zm_ids (name text primary key, id uuid);
grant all on zm_ids to anon, authenticated, service_role;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

\set S '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'
\set SUP '00000000-0000-0000-0000-00000000000e'
\set MOD '00000000-0000-0000-0000-000000000001'
\set MGR '00000000-0000-0000-0000-00000000000d'
\set F1 '00000000-0000-0000-0000-0000000000f1'
\set F2 '00000000-0000-0000-0000-0000000000f2'
\set BIZ '20000000-0000-0000-0000-00000000000a'

-- 1. A new ticket tells everyone with support access (not the customer, not moderators)
select zm_test.act_as(:'B');
insert into zm_ids select 't1', (public.open_ticket('other', 'Something went wrong', 'Please help me with this problem I have')).id;
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.count_for(:'SUP', 'staff.ticket_new'), '1', 'support is told about the new ticket');
select zm_test.expect_equal(zm_test.count_for(:'F1', 'staff.ticket_new'), '1', 'everyone with support access is told');
select zm_test.expect_equal(zm_test.count_for(:'MOD', 'staff.ticket_new'), '0', 'moderators are not');
select zm_test.expect_equal(zm_test.count_for(:'B', 'staff.ticket_new'), '0', 'the customer is not');
select zm_test.expect_equal((select link from public.notifications where user_id = :'SUP' and type = 'staff.ticket_new'), '/helpdesk/ticket/' || (select id from zm_ids where name = 't1'), 'the alert opens that ticket');

-- 2. A customer reply tells support while nobody has taken it, then only the person who took it
select zm_test.act_as(:'B');
select public.reply_ticket((select id from zm_ids where name = 't1'), 'Any news please?');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.count_for(:'SUP', 'staff.ticket_reply'), '1', 'support hears the reply');
select zm_test.expect_equal(zm_test.count_for(:'F1', 'staff.ticket_reply'), '1', 'so does the rest of support while untaken');
select zm_test.act_as(:'SUP', 'aal2');
select public.support_reply((select id from zm_ids where name = 't1'), 'I am looking into it', false);
select zm_test.act_as(:'B');
select public.reply_ticket((select id from zm_ids where name = 't1'), 'Thank you, waiting');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.count_for(:'SUP', 'staff.ticket_reply'), '2', 'the person who took it hears the next reply');
select zm_test.expect_equal(zm_test.count_for(:'F1', 'staff.ticket_reply'), '1', 'others do not');
select zm_test.expect_equal((select link from public.notifications where user_id = :'SUP' and type = 'staff.ticket_reply' order by created_at desc limit 1), '/helpdesk/ticket/' || (select id from zm_ids where name = 't1'), 'the reply alert opens that ticket');

-- 3. Reports and appeals tell moderators, and open the report
insert into zm_ids values ('l1', zm_test.fresh_listing(300));
insert into public.reports (id, reporter_id, target_type, target_id, reason) values ('70000000-0000-0000-0000-000000000001', :'B', 'listing', (select id from zm_ids where name = 'l1'), 'scam_or_fake');
select zm_test.expect_equal(zm_test.count_for(:'MOD', 'staff.report_new'), '1', 'moderators are told about a report');
select zm_test.expect_equal(zm_test.count_for(:'SUP', 'staff.report_new'), '0', 'support is not');
select zm_test.expect_equal((select link from public.notifications where user_id = :'MOD' and type = 'staff.report_new'), '/admin/report/70000000-0000-0000-0000-000000000001', 'the alert opens that report');
insert into public.appeals (user_id, target_type, target_id, message) values (:'B', 'user', :'B', 'Please look at this again, it was a mistake');
select zm_test.expect_equal(zm_test.count_for(:'MOD', 'staff.appeal_new'), '1', 'moderators are told about an appeal');

-- 4. Nothing here stops the report from being saved when alerting fails
select zm_test.expect_equal((select count(*)::text from public.reports), '1', 'the report was saved');

select 'Staff alert checks passed' as result;
rollback;

