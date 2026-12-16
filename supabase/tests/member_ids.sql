-- ID numbers for users, staff, sellers and businesses (0049).
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.act_as_guest() returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;
create function zm_test.act_as_admin() returns void language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function zm_test.expect_error(p_sql text, p_what text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected an error but the statement worked: %', p_what;
exception when others then
  if sqlerrm like 'Expected an error but%' then raise; end if;
end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null');
  end if;
end $$;
create function zm_test.q(p_sql text) returns text language plpgsql security definer as $$
declare r text; begin execute p_sql into r; return r; end $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000b1', 'sam@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000b2', 'bo@example.test',  '{"display_name":"Buyer Bo"}', now()),
  ('00000000-0000-0000-0000-0000000000b3', 'sue@example.test', '{"display_name":"Support Sue"}', now());
\set SAM '00000000-0000-0000-0000-0000000000b1'
\set BO  '00000000-0000-0000-0000-0000000000b2'
\set SUE '00000000-0000-0000-0000-0000000000b3'

-- ===== Everyone who signs up gets a USR number, in order, in the same shape =====
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'user' and subject_id in ('00000000-0000-0000-0000-0000000000b1','00000000-0000-0000-0000-0000000000b2','00000000-0000-0000-0000-0000000000b3')$q$), '3', 'three people, three numbers');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'user' and code !~ '^USR-[0-9]{6,}$'$q$), '0', 'user numbers look like USR-000123');
select zm_test.expect_equal(zm_test.q($q$select count(distinct code)::text from public.member_ids$q$), zm_test.q($q$select count(*)::text from public.member_ids$q$), 'no number is ever used twice');

-- ===== Staff, sellers and businesses get theirs the first time it applies =====
insert into public.admin_roles (user_id, role) values (:'SUE', 'support');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'staff' and code ~ '^STF-[0-9]{6,}$' and subject_id = '00000000-0000-0000-0000-0000000000b3'$q$), '1', 'staff number given with the first role');
insert into public.admin_roles (user_id, role) values (:'SUE', 'moderator');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'staff' and subject_id = '00000000-0000-0000-0000-0000000000b3'$q$), '1', 'a second role does not give a second number');

insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select :'SAM', c.id, l.id, 'Chair', 'A solid wooden chair for the kitchen table', 1000, 'used_good', 'draft', 'approved' from (select id from public.categories where slug = 'electronics' order by id limit 1) c, (select id from public.locations where area = 'Kabulonga' order by id limit 1) l limit 1;
insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select :'SAM', c.id, l.id, 'Table', 'A solid wooden table for the kitchen', 2000, 'used_good', 'draft', 'approved' from (select id from public.categories where slug = 'electronics' order by id limit 1) c, (select id from public.locations where area = 'Kabulonga' order by id limit 1) l limit 1;
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'seller' and code ~ '^SLR-[0-9]{6,}$' and subject_id = '00000000-0000-0000-0000-0000000000b1'$q$), '1', 'one seller number even after two listings');

insert into public.businesses (owner_id, name, slug) values (:'SAM', 'Sam Furniture', 'sam-furniture');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'business' and code ~ '^BIZ-[0-9]{6,}$'$q$), '1', 'business number given');

-- ===== A number is never handed out twice, even after the business is deleted =====
select zm_test.q($q$select code from public.member_ids where kind = 'business'$q$) as first_biz \gset
delete from public.businesses where slug = 'sam-furniture';
insert into public.businesses (owner_id, name, slug) values (:'SAM', 'Sam Beds', 'sam-beds');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.member_ids where kind = 'business'$q$), '2', 'the old number stays reserved');
select format($f$select (code <> %L)::text from public.member_ids where kind = 'business' and subject_id = (select id from public.businesses where slug = 'sam-beds')$f$, :'first_biz') as chk \gset
select zm_test.expect_equal(zm_test.q(:'chk'), 'true', 'the new business gets a new number');

-- ===== Reading =====
select zm_test.act_as(:'SAM');
select zm_test.expect_equal((select count(*)::text from public.my_member_ids()), '3', 'Sam sees user, seller and business numbers');
select zm_test.expect_equal((select string_agg(kind, ',' order by kind) from public.my_member_ids()), 'business,seller,user', 'kinds are right');
select zm_test.expect_error($q$select * from public.member_ids$q$, 'nobody reads the table directly');
select zm_test.expect_error($q$update public.member_ids set code = 'USR-000001'$q$, 'nobody edits a number');
select zm_test.act_as(:'BO');
select zm_test.expect_equal((select count(*)::text from public.my_member_ids()), '1', 'Bo only has a user number');
select zm_test.expect_error($q$select * from public.staff_member_codes('00000000-0000-0000-0000-0000000000b1')$q$, 'normal people cannot look others up');

-- Anyone can see a seller or business number; nobody can get a user or staff number this way.
select zm_test.act_as_guest();
select zm_test.expect_equal((select (public.public_member_code('seller', '00000000-0000-0000-0000-0000000000b1') ~ '^SLR-')::text), 'true', 'seller number is public');
select zm_test.expect_equal(public.public_member_code('user', '00000000-0000-0000-0000-0000000000b1'), null, 'user number is not public');
select zm_test.expect_equal(public.public_member_code('staff', '00000000-0000-0000-0000-0000000000b3'), null, 'staff number is not public');
select zm_test.expect_error($q$select * from public.my_member_ids()$q$, 'guests have no numbers');

-- ===== Staff search finds people by number =====
select zm_test.act_as(:'SUE', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.staff_member_codes('00000000-0000-0000-0000-0000000000b1')), '3', 'staff see all of Sam''s numbers');
select zm_test.act_as_admin();
select zm_test.q($q$select code from public.member_ids where kind = 'user' and subject_id = '00000000-0000-0000-0000-0000000000b1'$q$) as sam_code \gset
select zm_test.q($q$select code from public.member_ids where kind = 'business' and subject_id = (select id from public.businesses where slug = 'sam-beds')$q$) as biz_code \gset
select zm_test.act_as(:'SUE', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.trust_users('all', :'sam_code')), '1', 'search by USR number');
select zm_test.expect_equal((select display_name from public.trust_users('all', lower(:'sam_code'))), 'Seller Sam', 'search ignores capitals');
select zm_test.expect_equal((select display_name from public.trust_users('all', :'biz_code')), 'Seller Sam', 'a BIZ number finds the owner');
select zm_test.expect_equal((select count(*)::text from public.trust_users('all', 'USR-999999')), '0', 'unknown number finds nobody');
select zm_test.expect_equal((select count(*)::text from public.trust_users('all', 'Buyer')), '1', 'search by name still works');

-- Typing styles all mean the same number.
select zm_test.act_as_admin();
select zm_test.expect_equal(public.member_code_normalise('usr 123'), 'USR-000123', 'spaces and capitals');
select zm_test.expect_equal(public.member_code_normalise('USR000123'), 'USR-000123', 'no dash');
select zm_test.expect_equal(public.member_code_normalise('USR-1234567'), 'USR-1234567', 'numbers longer than 6 digits are kept whole');
select zm_test.expect_equal(public.member_code_normalise('ABC-1'), null, 'unknown kind');

rollback;
