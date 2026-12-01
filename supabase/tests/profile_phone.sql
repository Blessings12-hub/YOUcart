-- Private phone number on the account (0047).
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/profile_phone.sql
begin;

create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true);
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

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'one@example.test', '{"display_name":"Person One"}', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'two@example.test', '{"display_name":"Person Two"}', now());

-- Signed-out visitors cannot use either function.
select zm_test.act_as_guest();
select zm_test.expect_error($$select public.my_phone()$$, 'guest reads a phone');
select zm_test.expect_error($$select public.set_my_phone('0977123456')$$, 'guest saves a phone');

-- A person saves a number; any common spelling is NOT accepted by the database (the app cleans it first).
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_error($$select public.set_my_phone('0977123456')$$, 'local format is rejected by the database');
select zm_test.expect_error($$select public.set_my_phone('+260477123456')$$, 'number not starting 5, 7 or 9');
select zm_test.expect_equal(public.set_my_phone('+260551234567'), '+260551234567', 'a +2605 number is accepted');
select zm_test.expect_equal(public.set_my_phone('+260977123456'), '+260977123456', 'back to a 09 number');
select zm_test.expect_error($$select public.set_my_phone('+26097712345')$$, 'too short');
select zm_test.expect_equal(public.set_my_phone('+260977123456'), '+260977123456', 'save returns the number');
select zm_test.expect_equal(public.my_phone(), '+260977123456', 'read back own number');
select zm_test.expect_equal(public.set_my_phone('+260955000111'), '+260955000111', 'change number');
select zm_test.expect_equal(public.my_phone(), '+260955000111', 'changed number read back');

-- Nobody can read the table directly, and a second person sees only their own (empty) value.
select zm_test.expect_error($$select * from public.profile_contacts$$, 'direct select');
select zm_test.expect_error($$insert into public.profile_contacts (user_id, phone) values ('00000000-0000-0000-0000-0000000000a1', '+260977000000')$$, 'direct insert');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2');
select zm_test.expect_equal(public.my_phone(), null, 'other person sees nothing');
select zm_test.expect_equal(public.set_my_phone('+260966000222'), '+260966000222', 'second person saves');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_equal(public.my_phone(), '+260955000111', 'first number untouched');

-- An empty value removes the number.
select zm_test.expect_equal(public.set_my_phone('  '), null, 'clearing returns null');
select zm_test.expect_equal(public.my_phone(), null, 'cleared');

-- Marking the account deleted erases the number.
select zm_test.expect_equal(public.set_my_phone('+260977123456'), '+260977123456', 'saved again');
select zm_test.act_as_admin();
update public.profiles set deleted_at = now() where id = '00000000-0000-0000-0000-0000000000a1';
select zm_test.expect_equal(zm_test.q($$select count(*)::text from public.profile_contacts where user_id = '00000000-0000-0000-0000-0000000000a1'$$), '0', 'erased on delete');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_error($$select public.set_my_phone('+260977123456')$$, 'deleted account saves a phone');

rollback;
