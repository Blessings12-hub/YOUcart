-- Phase 6: nobody can change money by a side door. Buyers, sellers and staff without the right role cannot write
-- orders, payments, commission or the settings that hold prices and fees.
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
  ('00000000-0000-0000-0000-0000000000c1', 'buyer@example.test', '{"display_name":"Buyer"}', now()),
  ('00000000-0000-0000-0000-0000000000c2', 'mod@example.test', '{"display_name":"Mod"}', now()),
  ('00000000-0000-0000-0000-0000000000c3', 'fin@example.test', '{"display_name":"Fin"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000c2', 'moderator'),
  ('00000000-0000-0000-0000-0000000000c3', 'finance');
insert into public.platform_settings (key, value) values ('zz.commission_probe', '5'::jsonb)
  on conflict (key) do update set value = '5'::jsonb;

-- Ordinary people: no direct writes to money tables (permission refused, not just zero rows).
select zm_test.act_as('00000000-0000-0000-0000-0000000000c1');
select zm_test.expect_denied($$update public.orders set status = 'completed'$$, 'buyer changing an order status');
select zm_test.expect_denied($$insert into public.orders (buyer_id, seller_id, item_title, item_price_zmw) values (auth.uid(), auth.uid(), 'x', 1)$$, 'buyer inserting an order directly');
select zm_test.expect_denied($$update public.payments set amount_zmw = 1$$, 'buyer changing a payment');
select zm_test.expect_denied($$delete from public.payments$$, 'buyer deleting a payment');
select zm_test.expect_denied($$update public.orders set item_price_zmw = 1$$, 'buyer changing an item price');
select zm_test.expect_denied($$update public.payments set refunded_zmw = 1$$, 'buyer refunding themselves');
select zm_test.expect_denied($$update public.commission_rates set percent = 0$$, 'buyer changing commission');

-- Settings that hold fees: only a technical admin may write them.
update public.platform_settings set value = '0'::jsonb where key = 'zz.commission_probe';
select zm_test.act_as('00000000-0000-0000-0000-0000000000c2', 'aal2');
update public.platform_settings set value = '0'::jsonb where key = 'zz.commission_probe';
select zm_test.act_as('00000000-0000-0000-0000-0000000000c3', 'aal2');
update public.platform_settings set value = '0'::jsonb where key = 'zz.commission_probe';
select zm_test.expect_error($$insert into public.platform_settings (key, value) values ('zz.new', '1')$$, 'finance adding a setting');
select zm_test.act_as_admin();
select zm_test.expect_equal((select value::text from public.platform_settings where key = 'zz.commission_probe'), '5', 'fee setting unchanged by non tech staff');
do $$ begin raise notice 'PASS: money tamper'; end $$;
rollback;
