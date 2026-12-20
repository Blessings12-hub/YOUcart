-- Phase 5: what can each staff role actually call? Every SECURITY DEFINER function that signed-in people may run is
-- called once per staff role (second sign-in step passed) with made-up arguments. A function "answers" when it returns
-- data or does something without error. The table printed below shows which roles got an answer.
-- The test then enforces name-based rules: a department's functions may only answer to that department's role (and to
-- tech_admin), so a moderator cannot read finance, support cannot run media tools, and so on.
-- trust_stats is a set of counts shared by the trust departments (moderators and support), so it is allowed for both.
-- Functions every signed-in person may run (see no_role_function_probe.sql) are ignored here.
begin;
create schema zm_probe;
create table zm_probe.answered (fn text, role text);
create table zm_probe.skip (fn text primary key);
-- A person with no role: whatever answers here is "for everyone" and not a boundary question.
create function zm_probe.arg_literal(p_type oid) returns text language plpgsql as $$
declare t text := format_type(p_type, null); lbl text;
begin
  if t = 'uuid' then return quote_literal(gen_random_uuid()::text) || '::uuid';
  elsif t in ('text', 'character varying') then return quote_literal('x') || '::text';
  elsif t in ('integer', 'smallint', 'bigint', 'numeric', 'double precision', 'real') then return '1::' || t;
  elsif t = 'boolean' then return 'false';
  elsif t = 'date' then return 'current_date';
  elsif t in ('jsonb', 'json') then return quote_literal('[]') || '::' || t;
  elsif t like '%[]' then return quote_literal('{}') || '::' || t;
  elsif exists (select 1 from pg_enum where enumtypid = p_type) then
    select enumlabel into lbl from pg_enum where enumtypid = p_type order by enumsortorder limit 1;
    return quote_literal(lbl) || '::' || t;
  end if;
  return 'null::' || t;
end $$;

create function zm_probe.run_as(p_user uuid, p_role text) returns void language plpgsql as $$
declare r record; call_sql text; args text; n int; v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  for r in
    select p.proname, p.proargtypes::oid[] types, p.prorettype
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.prosecdef and p.prokind = 'f' and p.prorettype <> 'trigger'::regtype
      and has_function_privilege('authenticated', p.oid, 'execute')
    order by p.proname, p.oid
  loop
    select coalesce(string_agg(zm_probe.arg_literal(t), ', ' order by ord), '') into args from unnest(r.types) with ordinality as u(t, ord);
    call_sql := format('select count(*), max(left(s::text, 60)) from public.%I(%s) s', r.proname, args);
    begin
      execute 'set local role authenticated';
      execute call_sql into n, v;
      execute 'reset role';
      if r.prorettype = 'void'::regtype or (n > 0 and v is not null and v !~ '^\(?(null|\[\]|\{\}|f|false|0|"")?\)?$' and v <> '(1 row)') then
        insert into zm_probe.answered values (r.proname, p_role);
      end if;
    exception when others then
      execute 'reset role';
    end;
  end loop;
end $$;

insert into auth.users (id, email, raw_user_meta_data)
select ('00000000-0000-0000-0000-00000000' || lpad(to_hex(900 + row_number() over ()), 4, '0'))::uuid,
       'role-' || r || '@example.test', json_build_object('display_name', 'Role ' || r)::jsonb
from unnest(enum_range(null::public.admin_role)) r;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-000000000999', 'role-none@example.test', '{"display_name":"No role"}');
insert into public.admin_roles (user_id, role)
select u.id, r::public.admin_role from auth.users u join unnest(enum_range(null::public.admin_role)) r on u.email = 'role-' || r || '@example.test';

select zm_probe.run_as('00000000-0000-0000-0000-000000000999', 'none');
select zm_probe.run_as(u.id, split_part(split_part(u.email, '@', 1), '-', 2))
from auth.users u where u.email like 'role-%@example.test' and u.email <> 'role-none@example.test';

-- Print the table: one line per function that some role (not everyone) could use.
select a.fn, string_agg(a.role, ', ' order by a.role) roles
from zm_probe.answered a
where a.fn not in (select fn from zm_probe.answered where role = 'none')
group by a.fn order by a.fn;

do $$
declare bad text;
begin
  select string_agg(format('%s answered %s', fn, roles), '; ' order by fn) into bad from (
    select a.fn, string_agg(a.role, ', ' order by a.role) roles
    from zm_probe.answered a
    where a.fn not in (select fn from zm_probe.answered where role = 'none')
      and (
           (a.fn ~ '^(finance_|financial_)' and a.role not in ('finance', 'tech_admin'))
        or (a.fn ~ '^media_' and a.role not in ('media', 'tech_admin', 'moderator', 'support', 'finance'))
        or (a.fn ~ '^(trust_|verification_|seller_application_|business_application_)' and a.fn <> 'trust_stats' and a.role not in ('support', 'tech_admin'))
        or (a.fn ~ '^support_' and a.role not in ('support', 'tech_admin'))
        or (a.fn ~ '^(grant_admin_role|revoke_admin_role|grant_staff_permission|revoke_staff_permission|decide_admin_approval)' and a.role <> 'tech_admin')
      )
    group by a.fn
  ) x;
  if bad is not null then raise exception 'SECURITY: a staff role reached another department: %', bad; end if;
end $$;

-- Revoking a role takes effect on the very next call, even though the person's sign-in session is still valid.
do $$
declare uid uuid := (select id from auth.users where email = 'role-support@example.test');
        ok1 boolean; ok2 boolean;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  ok1 := public.has_staff_role('support');
  execute 'reset role';
  delete from public.admin_roles where user_id = uid and role = 'support';
  execute 'set local role authenticated';
  ok2 := public.has_staff_role('support');
  execute 'reset role';
  if not ok1 then raise exception 'test setup: support should have had the role'; end if;
  if ok2 then raise exception 'SECURITY: a revoked support role still works with the old sign-in session'; end if;
end $$;
-- Staff cannot write the roles table directly, only through the checked functions.
do $$
declare uid uuid := (select id from auth.users where email = 'role-moderator@example.test');
begin
  perform set_config('request.jwt.claims', json_build_object('sub', uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  begin
    insert into public.admin_roles (user_id, role) values (uid, 'tech_admin');
    execute 'reset role';
    raise exception 'SECURITY: a moderator could write admin_roles directly';
  exception when insufficient_privilege then execute 'reset role';
  end;
end $$;
rollback;
