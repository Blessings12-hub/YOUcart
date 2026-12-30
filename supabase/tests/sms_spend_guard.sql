-- The SMS spending guard (migration 0074): per-number and per-day limits, service role only.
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



-- Three codes to one number are fine, the fourth in the hour is refused.
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_hook_allow('+260977111111'), 'ok', 'first code');
select zm_test.expect_equal(public.sms_hook_allow('+260977111111'), 'ok', 'second code');
select zm_test.expect_equal(public.sms_hook_allow('+260977111111'), 'ok', 'third code');
select zm_test.expect_equal(public.sms_hook_allow('+260977111111'), 'phone_limit', 'fourth code in an hour');
-- Another number is not affected.
select zm_test.expect_equal(public.sms_hook_allow('+260977222222'), 'ok', 'a different number');

-- The daily cap stops everyone once reached (4 sent so far; cap of 4).
select zm_test.act_as_admin();
update public.platform_settings set value = to_jsonb(4) where key = 'sms.max_per_day';
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_hook_allow('+260977333333'), 'day_limit', 'daily cap');

-- The hourly cap for the whole app stops a burst from many different numbers (4 sent in the last hour; cap of 4).
select zm_test.act_as_admin();
update public.platform_settings set value = to_jsonb(300) where key = 'sms.max_per_day';
update public.platform_settings set value = to_jsonb(4) where key = 'sms.max_per_hour';
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_hook_allow('+260977555555'), 'day_limit', 'hourly cap');
select zm_test.act_as_admin();
update public.sms_hook_log set created_at = now() - interval '90 minutes';
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_hook_allow('+260977555555'), 'ok', 'hourly cap clears after an hour');
select zm_test.act_as_admin();
update public.platform_settings set value = to_jsonb(60) where key = 'sms.max_per_hour';

-- Rows older than a day no longer count, so the number and the daily total reset.
select zm_test.act_as_admin();
update public.sms_hook_log set created_at = now() - interval '25 hours';
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_hook_allow('+260977111111'), 'ok', 'allowed again after an hour');

-- The numbers are not stored as they are typed.
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.sms_hook_log where phone_hash like '%260977%'), '0', 'no plain numbers in the log');

-- Nobody but the service role may ask or read.
select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.sms_hook_allow('+260977444444')$q$, 'guest asking');
select zm_test.act_as('00000000-0000-0000-0000-00000000000a');
select zm_test.expect_error($q$select public.sms_hook_allow('+260977444444')$q$, 'signed-in user asking');
select zm_test.expect_error($q$select * from public.sms_hook_log$q$, 'signed-in user reading the log');

select zm_test.act_as_admin();
rollback;
