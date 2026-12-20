-- 0098: a technical admin cannot give themselves roles or permissions, but can still appoint someone else.
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.act_as_admin() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function zm_test.expect_error(p_sql text, p_what text) returns void language plpgsql as $$
begin execute p_sql; raise exception 'Expected an error but the statement worked: %', p_what;
exception when others then if sqlerrm like 'Expected an error but%' then raise; end if; end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null'); end if; end $$;

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000e1', 't1@example.test', '{"display_name":"Tech One"}', now()),
  ('00000000-0000-0000-0000-0000000000e2', 't2@example.test', '{"display_name":"Tech Two"}', now()),
  ('00000000-0000-0000-0000-0000000000e3', 'm1@example.test', '{"display_name":"Mod"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000e1', 'tech_admin'),
  ('00000000-0000-0000-0000-0000000000e3', 'moderator');

select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select zm_test.expect_error($$select public.grant_admin_role('00000000-0000-0000-0000-0000000000e1', 'finance')$$, 'tech admin giving themselves finance');
select zm_test.expect_error($$select public.grant_staff_permission('00000000-0000-0000-0000-0000000000e1', 'media.review', 'x')$$, 'tech admin giving themselves a permission');
select public.grant_admin_role('00000000-0000-0000-0000-0000000000e2', 'finance');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.admin_roles where user_id = '00000000-0000-0000-0000-0000000000e2' and role = 'finance'), '1', 'tech admin can appoint someone else');
select zm_test.expect_equal((select count(*)::text from public.admin_roles where user_id = '00000000-0000-0000-0000-0000000000e1' and role = 'finance'), '0', 'no self appointment happened');

-- A moderator, or a tech admin without the second sign-in step, cannot appoint anyone.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3', 'aal2');
select zm_test.expect_error($$select public.grant_admin_role('00000000-0000-0000-0000-0000000000e3', 'tech_admin')$$, 'moderator promoting themselves');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal1');
select zm_test.expect_error($$select public.grant_admin_role('00000000-0000-0000-0000-0000000000e2', 'moderator')$$, 'tech admin without two-step sign-in');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: no self granted staff power'; end $$;
rollback;
