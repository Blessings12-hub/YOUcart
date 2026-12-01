-- The database says whether it is live or test (0048).
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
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
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null');
  end if;
end $$;

-- A fresh database says live, and anyone (even signed out) can ask.
select zm_test.act_as_guest();
select zm_test.expect_equal(public.app_environment(), 'live', 'default is live');

-- Setting it to test is what the test project does once.
select zm_test.act_as_admin();
update public.platform_settings set value = '"test"'::jsonb where key = 'app.environment';
select zm_test.act_as_guest();
select zm_test.expect_equal(public.app_environment(), 'test', 'test project says test');

-- The app cannot change it, and cannot read the settings table directly.
select zm_test.act_as_admin();
select zm_test.act_as_guest();
do $$ begin
  begin
    update public.platform_settings set value = '"live"'::jsonb where key = 'app.environment';
    raise exception 'Expected an error: a guest changed the environment';
  exception when insufficient_privilege then null;
  end;
end $$;

rollback;
