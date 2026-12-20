-- Phase 7: the "too many requests" limits really stop a person, the limit can be tuned in settings,
-- one person's activity never counts against another, and a real action (reporting) is covered.
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.claims(p_user uuid) returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true); end $$;
create function zm_test.act_as_admin() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function zm_test.expect_error(p_sql text, p_what text) returns void language plpgsql as $$
begin execute p_sql; raise exception 'Expected an error but the statement worked: %', p_what;
exception when others then if sqlerrm like 'Expected an error but%' then raise; end if; end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null'); end if; end $$;

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000f1', 'r1@example.test', '{"display_name":"Rate One"}', now()),
  ('00000000-0000-0000-0000-0000000000f2', 'r2@example.test', '{"display_name":"Rate Two"}', now());

-- 1. The shared limiter: the third call inside the window is refused, the first two work.
select zm_test.claims('00000000-0000-0000-0000-0000000000f1');
select public.enforce_rate_limit('zz_test', 2, 60);
select public.enforce_rate_limit('zz_test', 2, 60);
select zm_test.expect_error($$select public.enforce_rate_limit('zz_test', 2, 60)$$, 'third call inside the window');
-- Another person is not affected.
select zm_test.claims('00000000-0000-0000-0000-0000000000f2');
select public.enforce_rate_limit('zz_test', 2, 60);
-- Other actions are counted separately.
select zm_test.claims('00000000-0000-0000-0000-0000000000f1');
select public.enforce_rate_limit('zz_other', 2, 60);

-- 2. Staff can tighten a limit from settings (stored as a platform setting).
select zm_test.act_as_admin();
insert into public.platform_settings (key, value) values ('rate_limit.zz_tuned.max', '1'::jsonb)
  on conflict (key) do update set value = excluded.value;
select zm_test.claims('00000000-0000-0000-0000-0000000000f2');
select public.enforce_rate_limit('zz_tuned', 50, 60);
select zm_test.expect_error($$select public.enforce_rate_limit('zz_tuned', 50, 60)$$, 'tightened limit of 1');

-- 3. Old activity falls out of the window.
select zm_test.act_as_admin();
update public.rate_limit_log set created_at = now() - interval '2 hours'
  where user_id = '00000000-0000-0000-0000-0000000000f1' and action = 'zz_test';
select zm_test.claims('00000000-0000-0000-0000-0000000000f1');
select public.enforce_rate_limit('zz_test', 2, 60);

-- 4. Nobody can wipe or edit their own counter to get round it.
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select zm_test.expect_error($$delete from public.rate_limit_log$$, 'deleting the counter');
select zm_test.expect_error($$update public.rate_limit_log set created_at = now() - interval '9 days'$$, 'editing the counter');
select zm_test.expect_error($$insert into public.rate_limit_log (user_id, action) values (auth.uid(), 'x')$$, 'writing the counter');

-- 5. A real action: the 21st report in a day is refused (limit 20 a day).
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
do $$ declare i int; begin
  for i in 1..20 loop
    insert into public.reports (target_type, target_id, reason) values ('listing', gen_random_uuid(), 'other');
  end loop;
end $$;
select zm_test.expect_error($$insert into public.reports (target_type, target_id, reason) values ('listing', gen_random_uuid(), 'other')$$, 'the 21st report in a day');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: rate limits'; end $$;
rollback;
