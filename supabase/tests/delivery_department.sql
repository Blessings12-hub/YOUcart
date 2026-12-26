-- Delivery department milestone 1: switch, delivery administrator, companies, isolation, audit log.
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
create function zm_test.expect_denied(p_sql text, p_what text) returns void language plpgsql as $$
begin execute p_sql; raise exception 'Expected a refusal but the statement worked: %', p_what;
exception when insufficient_privilege then null; end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null'); end if; end $$;


insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000d1', 'tech@example.test', '{"display_name":"Tech"}', now()),
  ('00000000-0000-0000-0000-0000000000d2', 'dadmin@example.test', '{"display_name":"Delivery Admin"}', now()),
  ('00000000-0000-0000-0000-0000000000d3', 'mgr1@example.test', '{"display_name":"Manager One"}', now()),
  ('00000000-0000-0000-0000-0000000000d4', 'mgr2@example.test', '{"display_name":"Manager Two"}', now()),
  ('00000000-0000-0000-0000-0000000000d5', 'nobody@example.test', '{"display_name":"Nobody"}', now()),
  ('00000000-0000-0000-0000-0000000000d6', 'mod@example.test', '{"display_name":"Mod"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000d1', 'tech_admin'), ('00000000-0000-0000-0000-0000000000d6', 'moderator');

-- 0. Everything is off by default, and the switches are known to the switch list.
select zm_test.expect_equal((select public.feature_on('delivery.department.enabled')::text), 'false', 'department switch off by default');
select zm_test.expect_equal((select public.feature_on('delivery.pricing.enabled')::text), 'false', 'pricing switch off by default');
select zm_test.expect_equal((select public.feature_on('delivery.settlement.enabled')::text), 'false', 'settlement switch off by default');
select zm_test.expect_equal((select count(*)::text from unnest(public.feature_keys()) k where k like 'delivery.%' and k in ('delivery.department.enabled','delivery.pricing.enabled','delivery.settlement.enabled')), '3', 'switch keys registered');

-- While the switch is off, nobody can apply.
select zm_test.act_as('00000000-0000-0000-0000-0000000000d3');
select zm_test.expect_error($$select public.delivery_company_apply('Swift Riders', '0971000001')$$, 'applying while switched off');

-- Turn the switch on (technical admin, with a reason).
select zm_test.act_as('00000000-0000-0000-0000-0000000000d1', 'aal2');
select public.feature_switch_set('delivery.department.enabled', true, 'testing the delivery department');

-- Appointing a delivery administrator: tech admin only, not self, needs a reason.
select zm_test.expect_error($$select public.delivery_admin_grant('00000000-0000-0000-0000-0000000000d1', 'myself please')$$, 'self appointment');
select zm_test.expect_error($$select public.delivery_admin_grant('00000000-0000-0000-0000-0000000000d2', '')$$, 'no reason');
select public.delivery_admin_grant('00000000-0000-0000-0000-0000000000d2', 'runs delivery for YOUcart');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d6', 'aal2');
select zm_test.expect_error($$select public.delivery_admin_grant('00000000-0000-0000-0000-0000000000d5', 'moderator tries')$$, 'moderator appointing');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d5');
select zm_test.expect_error($$select public.delivery_admin_grant('00000000-0000-0000-0000-0000000000d5', 'nobody tries')$$, 'ordinary person appointing');

-- Two companies apply.
select zm_test.act_as('00000000-0000-0000-0000-0000000000d3');
select public.delivery_company_apply('Swift Riders', '0971000001', 'a@example.test') as c1 \gset
select set_config('zm.c1', :'c1', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000d4');
select public.delivery_company_apply('Road Runners', '0971000002') as c2 \gset
select set_config('zm.c2', :'c2', false);
select zm_test.expect_error($$select public.delivery_company_apply('swift riders', '0971000003')$$, 'duplicate name');
select zm_test.expect_error($$select public.delivery_company_apply('X', '0971000003')$$, 'name too short');

-- Isolation: each manager sees only their own company, and nobody can read the tables directly.
select zm_test.expect_equal((select jsonb_array_length(public.delivery_company_mine())::text), '1', 'manager two sees one company');
select zm_test.expect_equal((select public.delivery_company_mine() -> 0 ->> 'name'), 'Road Runners', 'manager two sees own company');
select zm_test.expect_denied($$select * from public.delivery_companies$$, 'reading companies directly');
select zm_test.expect_denied($$select * from public.delivery_audit$$, 'reading audit directly');
select zm_test.expect_denied($$update public.delivery_companies set status = 'approved'$$, 'self approving directly');
select zm_test.expect_error($$select public.delivery_company_review(current_setting('zm.c2')::uuid, 'approve', null)$$, 'manager approving own company');
select zm_test.expect_error($$select public.delivery_company_list()$$, 'manager listing every company');
select zm_test.expect_error($$select public.delivery_audit_list(null)$$, 'manager reading the whole audit');
select zm_test.claims('00000000-0000-0000-0000-0000000000d4');
select zm_test.expect_equal((select public.is_delivery_manager(current_setting('zm.c2')::uuid)::text), 'false', 'pending company has no active manager yet');

-- The delivery administrator reviews (second step needed).
select zm_test.act_as('00000000-0000-0000-0000-0000000000d2', 'aal1');
select zm_test.expect_error($$select public.delivery_company_list()$$, 'admin without two-step sign in');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d2', 'aal2');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_company_list('pending'))::text), '2', 'admin sees both pending');
select zm_test.expect_error($$select public.delivery_company_review(current_setting('zm.c1')::uuid, 'suspend', 'too early')$$, 'suspending a pending company');
select zm_test.expect_error($$select public.delivery_company_review(current_setting('zm.c1')::uuid, 'reject', null)$$, 'rejecting without a reason');
select public.delivery_company_review(current_setting('zm.c1')::uuid, 'approve', null);
select public.delivery_company_review(current_setting('zm.c2')::uuid, 'reject', 'documents missing');
select zm_test.expect_error($$select public.delivery_company_review(current_setting('zm.c1')::uuid, 'approve', null)$$, 'approving twice');
select public.delivery_company_review(current_setting('zm.c1')::uuid, 'suspend', 'complaint under review');
select public.delivery_company_review(current_setting('zm.c1')::uuid, 'reactivate', null);

-- Only an approved company has an active manager; the other manager cannot read it.
select zm_test.act_as('00000000-0000-0000-0000-0000000000d3');
select zm_test.claims('00000000-0000-0000-0000-0000000000d3');
select zm_test.expect_equal((select public.is_delivery_manager(current_setting('zm.c1')::uuid)::text), 'true', 'approved company manager');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_audit_list(current_setting('zm.c1')::uuid))::text), '4', 'own audit trail (apply, approve, suspend, reactivate)');
select zm_test.expect_error($$select public.delivery_audit_list(current_setting('zm.c2')::uuid)$$, 'reading another company audit');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d4');
select zm_test.claims('00000000-0000-0000-0000-0000000000d4');
select zm_test.expect_equal((select public.is_delivery_manager(current_setting('zm.c1')::uuid)::text), 'false', 'other manager is not a manager of company one');
select zm_test.expect_error($$select public.delivery_audit_list(current_setting('zm.c1')::uuid)$$, 'other company manager reading audit');

-- The audit log cannot be edited or deleted, even by the database owner.
select zm_test.act_as_admin();
select zm_test.expect_error($$update public.delivery_audit set action = 'changed'$$, 'editing audit');
select zm_test.expect_error($$delete from public.delivery_audit$$, 'deleting audit');
select zm_test.expect_equal((select count(*)::text from public.delivery_audit where action = 'delivery_admin.grant'), '1', 'admin appointment audited');
select zm_test.expect_equal((select count(*)::text from public.audit_logs where action = 'delivery_admin.grant'), '1', 'admin appointment in the staff audit as well');

-- Revoking the delivery admin takes effect on the next call.
select zm_test.act_as('00000000-0000-0000-0000-0000000000d1', 'aal2');
select public.delivery_admin_revoke('00000000-0000-0000-0000-0000000000d2', 'left the team');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d2', 'aal2');
select zm_test.expect_error($$select public.delivery_company_list()$$, 'revoked admin');

-- Switching the department off hides it again.
select zm_test.act_as('00000000-0000-0000-0000-0000000000d1', 'aal2');
select public.feature_switch_set('delivery.department.enabled', false, 'testing switch off');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d3');
select zm_test.expect_equal((select public.delivery_company_mine()::text), '[]', 'switched off hides companies');
select zm_test.claims('00000000-0000-0000-0000-0000000000d3');
select zm_test.expect_equal((select public.is_delivery_manager(current_setting('zm.c1')::uuid)::text), 'false', 'switched off removes manager power');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: delivery department m1'; end $$;
rollback;
