-- 0097: private profile status and unpublished businesses are not readable by other signed-in people.
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.act_as_guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '{"role":"anon"}', true); execute 'set local role anon'; end $$;
create function zm_test.act_as_admin() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function zm_test.expect_error(p_sql text, p_what text) returns void language plpgsql as $$
begin execute p_sql; raise exception 'Expected an error but the statement worked: %', p_what;
exception when others then if sqlerrm like 'Expected an error but%' then raise; end if; end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null'); end if; end $$;

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'pa@example.test', '{"display_name":"Alice"}', now()),
  ('00000000-0000-0000-0000-0000000000b1', 'pb@example.test', '{"display_name":"Bob"}', now()),
  ('00000000-0000-0000-0000-0000000000c1', 'pc@example.test', '{"display_name":"Cara"}', now());
update public.profiles set account_state = 'suspended' where id = '00000000-0000-0000-0000-0000000000a1';
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000c1', 'moderator');

insert into public.businesses (id, owner_id, name, slug, description, publish_state) values
  ('21000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000a1', 'Alice Draft Shop', 'alice-draft-shop', 'not published', 'none'),
  ('21000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000b1', 'Bob Live Shop', 'bob-live-shop', 'published', 'active');

-- 1. Bob cannot read Alice's private status columns, directly or by joining.
select zm_test.act_as('00000000-0000-0000-0000-0000000000b1');
select zm_test.expect_error($$select account_state from public.profiles$$, 'reading account_state of profiles');
select zm_test.expect_error($$select seller_status from public.profiles$$, 'reading seller_status of profiles');
select zm_test.expect_error($$select deleted_at from public.profiles$$, 'reading deleted_at of profiles');
select zm_test.expect_error($$select terms_version, terms_accepted_at from public.profiles$$, 'reading terms columns of profiles');
select zm_test.expect_error($$select * from public.profiles$$, 'select * on profiles');
select zm_test.expect_equal((select display_name from public.profiles where id = '00000000-0000-0000-0000-0000000000a1'), 'Alice', 'public name is still readable');
select zm_test.expect_equal((select count(*) from public.my_profile_status())::text, '1', 'own status row');
select zm_test.expect_equal((select account_state from public.my_profile_status()), 'active', 'Bob sees only his own state');
select zm_test.expect_error($$select * from public.staff_account_states(array['00000000-0000-0000-0000-0000000000a1']::uuid[])$$, 'non-staff reading account states');

-- 2. Businesses: Bob sees his own and published ones, not Alice's unpublished shop.
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000a1')::text, '0', 'unpublished business of someone else');
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000b1')::text, '1', 'own published business');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000a1')::text, '1', 'owner reads own unpublished business');
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000b1')::text, '1', 'published business of someone else');
select zm_test.expect_equal((select account_state from public.my_profile_status()), 'suspended', 'Alice sees her own state');

-- 3. Staff (second sign-in step passed) can read states and unpublished businesses; without it they cannot.
select zm_test.act_as('00000000-0000-0000-0000-0000000000c1', 'aal1');
select zm_test.expect_error($$select * from public.staff_account_states(array['00000000-0000-0000-0000-0000000000a1']::uuid[])$$, 'staff without two-step sign-in');
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000a1')::text, '0', 'staff without two-step sign-in sees unpublished business');
select zm_test.act_as('00000000-0000-0000-0000-0000000000c1', 'aal2');
select zm_test.expect_equal((select account_state from public.staff_account_states(array['00000000-0000-0000-0000-0000000000a1']::uuid[])), 'suspended', 'staff reads state');
select zm_test.expect_equal((select count(*) from public.businesses where id = '21000000-0000-0000-0000-0000000000a1')::text, '1', 'staff reads unpublished business');

-- 4. Guests: nothing private.
select zm_test.act_as_guest();
select zm_test.expect_error($$select account_state from public.profiles$$, 'guest reading profiles');
select zm_test.expect_error($$select * from public.businesses$$, 'guest reading businesses table');
select zm_test.expect_error($$select * from public.my_profile_status()$$, 'guest calling my_profile_status');
select zm_test.expect_error($$select * from public.staff_account_states('{}')$$, 'guest calling staff_account_states');

-- 5. One person's notifications and favourites are invisible to another.
select zm_test.act_as_admin();
select public.notify('00000000-0000-0000-0000-0000000000a1', 'orders', 'order.test', 'Private', null, '/orders', 'k1');
select zm_test.act_as('00000000-0000-0000-0000-0000000000b1');
select zm_test.expect_equal((select count(*) from public.notifications where user_id = '00000000-0000-0000-0000-0000000000a1')::text, '0', 'reading another person''s notifications');
select zm_test.expect_equal((select count(*) from public.notification_preferences where user_id = '00000000-0000-0000-0000-0000000000a1')::text, '0', 'reading another person''s notification settings');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: profile and business privacy checks'; end $$;
rollback;
