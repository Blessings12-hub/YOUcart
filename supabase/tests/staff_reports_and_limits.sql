-- 0085: staff reports are closed to ordinary users and open to the right staff; new rate limits bite.
begin;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000c1', 'rep-user@example.test', '{"display_name":"Rep User"}'),
  ('00000000-0000-0000-0000-0000000000c2', 'rep-tech@example.test', '{"display_name":"Rep Tech"}');
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000c2', 'tech_admin');

create schema zm_test;
grant usage on schema zm_test to authenticated;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal2') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.must_fail(p_sql text, p_what text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'SECURITY: % worked for an ordinary user', p_what;
exception when insufficient_privilege then null;
end $$;
grant execute on function zm_test.must_fail(text, text) to authenticated;

select zm_test.act_as('00000000-0000-0000-0000-0000000000c1');
select zm_test.must_fail($$select * from public.security_signals(1)$$, 'security_signals');
select zm_test.must_fail($$select public.daily_operations_summary(null)$$, 'daily summary');
select zm_test.must_fail($$select * from public.staff_activity_report(7)$$, 'staff activity report');
select zm_test.must_fail($$select * from public.seller_performance(90, 10)$$, 'seller performance');

reset role;
select zm_test.act_as('00000000-0000-0000-0000-0000000000c2');
do $$
declare s jsonb;
begin
  perform * from public.security_signals(1);
  perform * from public.staff_activity_report(7);
  perform * from public.seller_performance(90, 10);
  s := public.daily_operations_summary(null);
  if s -> 'new_accounts' is null then raise exception 'Daily summary should list new accounts'; end if;
  if s -> 'payments_succeeded_zmw' is null then raise exception 'Tech admin should see money lines'; end if;
end $$;

-- A rate limit bites: after 10 appeals in a day the next one is refused (checked before anything else).
reset role;
insert into public.rate_limit_log (user_id, action)
select '00000000-0000-0000-0000-0000000000c1', 'appeal' from generate_series(1, 10);
select zm_test.act_as('00000000-0000-0000-0000-0000000000c1', 'aal1');
do $$
declare blocked boolean := false;
begin
  begin
    insert into public.appeals (target_type, target_id, message)
    values ('listing', gen_random_uuid(), 'please look again');
  exception when sqlstate '54000' then blocked := true;
  end;
  if not blocked then raise exception 'The appeal rate limit did not stop the 11th appeal'; end if;
end $$;
rollback;
