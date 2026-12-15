-- Staff alerts and customer notices are separate inboxes (migration 0090). Run against a local or staging database, never production.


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
  ('00000000-0000-0000-0000-0000000000b1', 'buyer@example.test', '{"display_name":"Buyer"}', now()),
  ('00000000-0000-0000-0000-0000000000e1', 'sup@example.test',   '{"display_name":"Support"}', now());
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000e1', 'support');

-- A staff alert is created for staff, never for an ordinary customer.
select public.notify('00000000-0000-0000-0000-0000000000e1', 'staff', 'staff.test', 'Staff alert', null, null, 's1');
select public.notify('00000000-0000-0000-0000-0000000000b1', 'staff', 'staff.test', 'Staff alert', null, null, 's2');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = '00000000-0000-0000-0000-0000000000b1'), '0', 'a customer gets no staff alert');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = '00000000-0000-0000-0000-0000000000e1'), '1', 'staff get the staff alert');

-- The staff person also gets a customer notice (their own order, say).
select public.notify('00000000-0000-0000-0000-0000000000e1', 'orders', 'order.test', 'Your order', null, null, 'o1');

-- Staff signed in with two-factor: staff inbox has only staff alerts, customer count has only the order.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select zm_test.expect_equal(public.unread_notification_count('staff')::text, '1', 'staff number counts staff alerts only');
select zm_test.expect_equal(public.unread_notification_count()::text, '1', 'customer number leaves staff alerts out');
select zm_test.expect_equal((select count(*)::text from public.notifications where category = 'staff'), '1', 'staff can read staff alerts');
select public.mark_all_notifications_read(null);
select zm_test.expect_equal(public.unread_notification_count('staff')::text, '1', 'marking customer notices read leaves staff alerts alone');
select zm_test.expect_equal(public.unread_notification_count()::text, '0', 'customer notices were cleared');

-- Without two-factor staff cannot read staff alerts, and the staff number is 0.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal1');
select zm_test.expect_equal((select count(*)::text from public.notifications where category = 'staff'), '0', 'no staff alerts without two-factor');
select zm_test.expect_equal(public.unread_notification_count('staff')::text, '0', 'staff number is 0 without two-factor');

-- Someone whose staff role was removed no longer sees old staff alerts.
select zm_test.act_as_admin();
insert into public.notifications (user_id, category, type, title, dedupe_key)
  values ('00000000-0000-0000-0000-0000000000b1', 'staff', 'staff.old', 'Old staff alert', 'old1');
select zm_test.act_as('00000000-0000-0000-0000-0000000000b1', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.notifications), '0', 'a customer cannot read a staff alert even if one exists');
select zm_test.expect_equal(public.unread_notification_count()::text, '0', 'and it is not counted');

-- No function still files a staff-only notice under the customer "Account" category, or links to the general list.
select zm_test.expect_equal((select count(*)::text from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and (p.prosrc ~ $re$'account',\s*'(staff_vote\.|verification_assigned|media\.)$re$ or p.prosrc like '%''/trust/applications''%')), '0', 'staff-only notices are filed under staff');

select 'Staff and customer notification checks passed' as result;
rollback;
