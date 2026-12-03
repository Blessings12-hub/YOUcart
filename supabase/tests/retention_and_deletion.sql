-- Retention and account deletion (migration 0057).
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/retention_and_deletion.sql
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

create function zm_test.q(p_sql text) returns text language plpgsql security definer as $$
declare r text; begin execute p_sql into r; return r; end $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"display_name":"Anna"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"display_name":"Bwalya"}', now());
\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'

-- Who may run the retention jobs
select zm_test.act_as(:'A');
select zm_test.expect_error($q$select public.run_retention_jobs()$q$, 'ordinary users cannot run retention');
select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.run_retention_jobs()$q$, 'visitors cannot run retention');
select zm_test.act_as_service();
select zm_test.expect_equal((public.run_retention_jobs() ->> 'purge_expired_data'), 'done', 'the service worker can run every purge');

-- Old rejected applications lose the numbers typed into them; current ones keep theirs.
select zm_test.act_as_admin();
insert into public.seller_applications (user_id, status, decided_at) values (:'A', 'rejected', now() - interval '40 days');
insert into public.seller_application_private (application_id, id_number, residential_address)
  select id, '123456/10/1', 'Plot 5, Kabulonga Road' from public.seller_applications where user_id = :'A';
insert into public.seller_applications (user_id, status, decided_at) values (:'B', 'rejected', now() - interval '3 days');
insert into public.seller_application_private (application_id, id_number, residential_address)
  select id, '654321/10/1', 'Plot 9, Roma Road' from public.seller_applications where user_id = :'B';
select zm_test.act_as_service();
select zm_test.expect_equal((public.run_retention_jobs() ->> 'application_numbers_cleared'), '1', 'only the old rejected application is cleared');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.seller_application_private where id_number is null$z$), '1', 'old numbers are gone');
select zm_test.expect_equal(zm_test.q($z$select id_number from public.seller_application_private where id_number is not null$z$), '654321/10/1', 'recent numbers are kept');

-- Account deletion removes what the Privacy Notice says it removes.
insert into public.profile_contacts (user_id, phone) values (:'B', '+260971000333');
insert into public.referral_codes (user_id, code) values (:'B', 'ABCDEFGH');
insert into public.marketing_consents (user_id, granted) values (:'B', true);
select zm_test.act_as(:'B');
select public.account_delete('testing');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.profile_contacts where user_id = '00000000-0000-0000-0000-00000000000b'$z$), '0', 'telephone number removed');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.referral_codes where user_id = '00000000-0000-0000-0000-00000000000b'$z$), '0', 'invite code removed');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.marketing_consents where user_id = '00000000-0000-0000-0000-00000000000b'$z$), '0', 'marketing choice removed');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.seller_application_private where id_number is not null or residential_address is not null$z$), '0', 'typed identity numbers and addresses removed');
select zm_test.expect_equal(zm_test.q($z$select display_name from public.profiles where id = '00000000-0000-0000-0000-00000000000b'$z$), 'Deleted user', 'the profile is anonymised');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.audit_logs where action = 'account.deleted'$z$), '1', 'deletion is audited');

rollback;
