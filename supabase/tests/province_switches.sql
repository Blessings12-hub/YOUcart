-- Province switches (0095). Rolls itself back.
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
  ('00000000-0000-0000-0000-0000000000a1', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'tech@example.test',   '{"display_name":"Tech Tom"}', now()),
  ('00000000-0000-0000-0000-0000000000a3', 'fin@example.test',    '{"display_name":"Fin Fay"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000a2', 'tech_admin'),
  ('00000000-0000-0000-0000-0000000000a3', 'finance');
\set SELLER '00000000-0000-0000-0000-0000000000a1'
\set TECH   '00000000-0000-0000-0000-0000000000a2'
\set FIN    '00000000-0000-0000-0000-0000000000a3'

-- A town in the Copperbelt (seeded by 0093) and one in Lusaka.
create function zm_test.copper() returns integer language sql security definer as $$ select id from public.locations where province = 'Copperbelt' and area is null order by id limit 1 $$;
create function zm_test.lusaka() returns integer language sql security definer as $$ select id from public.locations where province = 'Lusaka' order by id limit 1 $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

-- ===== Starting point: only Lusaka is open =====
-- (the test runner opens every province for the older tests, so close them again here)
update public.platform_settings set value = '0' where key like 'region.%' and key <> 'region.lusaka.enabled';
select zm_test.act_as_guest();
select zm_test.expect_equal(array_to_string(public.open_provinces(), ','), 'Lusaka', 'a guest sees only Lusaka open');
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(array_to_string(public.open_provinces(), ','), 'Lusaka', 'a signed-in person sees only Lusaka open');
select zm_test.expect_equal(public.province_open('Copperbelt')::text, 'false', 'Copperbelt starts closed');
select zm_test.expect_equal(public.province_open('Nowhere')::text, 'false', 'an unknown province counts as closed');

-- ===== Saving a place in a closed province is refused with a clear message =====
select zm_test.act_as(:'SELLER');
select zm_test.expect_error(format('update public.profiles set location_id = %s where id = %L', zm_test.copper(), :'SELLER'), 'home town in a closed province');
select zm_test.expect_error(format($f$select public.save_address(p_label => 'Shop', p_kind => 'both', p_location_id => %s, p_street => 'Main road')$f$, zm_test.copper()), 'address in a closed province');
-- Lusaka still works.
update public.profiles set location_id = zm_test.lusaka() where id = :'SELLER';

-- ===== Only the technical admin can flip a province, and it needs a reason =====
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.feature_switch_set('region.copperbelt.enabled', true, 'Opening the Copperbelt')$q$, 'a seller cannot open a province');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.feature_switch_set('region.copperbelt.enabled', true, 'Opening the Copperbelt')$q$, 'finance cannot open a province');
select zm_test.act_as(:'TECH', 'aal2');
select zm_test.expect_error($q$select public.feature_switch_set('region.copperbelt.enabled', true, '')$q$, 'a reason is needed');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.feature_switches_status()) e where e ->> 'key' like 'region.%'), '10', 'ten provinces are in the switch list');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.feature_switches_status()) e where e ->> 'key' like 'region.%' and (e ->> 'on')::boolean), '1', 'one province is on in the list');

-- ===== Opening a province =====
select public.feature_switch_set('region.copperbelt.enabled', true, 'Opening the Copperbelt');
select zm_test.expect_equal(array_to_string(public.open_provinces(), ','), 'Copperbelt,Lusaka', 'Copperbelt is now open');
select zm_test.act_as(:'SELLER');
update public.profiles set location_id = zm_test.copper() where id = :'SELLER';
select zm_test.expect_equal((select location_id::text from public.profiles where id = :'SELLER'), zm_test.copper()::text, 'a Copperbelt home town can be saved once open');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.audit_logs where action = 'feature_switch.set' and target_id = 'region.copperbelt.enabled'), '1', 'the change is in the audit log');

-- ===== Closing it again does not break what is already there, but blocks new changes =====
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('region.copperbelt.enabled', false, 'Pausing the Copperbelt');
select zm_test.act_as(:'SELLER');
-- other fields still save while the home town stays the same
update public.profiles set bio = 'Still selling' where id = :'SELLER';
select zm_test.expect_equal((select bio from public.profiles where id = :'SELLER'), 'Still selling', 'existing place in a closed province does not block other edits');
-- the old place is still readable
select zm_test.expect_equal((select count(*)::text from public.locations where id = zm_test.copper()), '1', 'places in closed provinces stay readable');
-- but moving to another closed place is refused
select zm_test.expect_error(format('update public.profiles set location_id = (select id from public.locations where province = %L and area is null order by id limit 1) where id = %L', 'Southern', :'SELLER'), 'moving to another closed province');

-- ===== The last open province cannot be closed =====
select zm_test.act_as(:'TECH', 'aal2');
select zm_test.expect_error($q$select public.feature_switch_set('region.lusaka.enabled', false, 'Closing everything')$q$, 'last open province cannot be closed');

-- ===== Ordinary switches still work =====
select public.feature_switch_set('promotion.enabled', true, 'Testing a normal switch');
select zm_test.expect_equal(zm_test.q($q$select public.feature_on('promotion.enabled')::text$q$), 'true', 'normal switch turned on');

select 'Province switch checks passed' as result;
rollback;
