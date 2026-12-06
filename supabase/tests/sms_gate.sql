-- The text message gate (migration 0067): only the service role may ask, and it follows the staff switch.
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



-- Switch is OFF by default.
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_sending_allowed()::text, 'false', 'gate closed while the switch is off');

-- Nobody else may ask.
select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.sms_sending_allowed()$q$, 'guest asking the gate');
select zm_test.act_as('00000000-0000-0000-0000-00000000000a');
select zm_test.expect_error($q$select public.sms_sending_allowed()$q$, 'signed-in user asking the gate');

-- Turning the switch on opens the gate.
select zm_test.act_as_admin();
update public.platform_settings set value = to_jsonb(1) where key = 'sms.verification.enabled';
select zm_test.act_as_service();
select zm_test.expect_equal(public.sms_sending_allowed()::text, 'true', 'gate open while the switch is on');

select zm_test.act_as_admin();
rollback;
