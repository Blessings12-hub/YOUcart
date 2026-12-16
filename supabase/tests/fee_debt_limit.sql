-- Fees owed, the unpaid-fees limit and one-off charges (migration 0068).
-- Run against a local or staging database, never production.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/fee_debt_limit.sql

begin;

create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;

create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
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
  ('00000000-0000-0000-0000-0000000000e1', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000e3', 'fin@example.test',    '{"display_name":"Fin Fay"}', now()),
  ('00000000-0000-0000-0000-0000000000e4', 'tech@example.test',   '{"display_name":"Tech Tom"}', now()),
  ('00000000-0000-0000-0000-0000000000e5', 'other@example.test',  '{"display_name":"Other Olu"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000e3', 'finance'),
  ('00000000-0000-0000-0000-0000000000e4', 'tech_admin');
\set SELLER '00000000-0000-0000-0000-0000000000e1'
\set FIN    '00000000-0000-0000-0000-0000000000e3'
\set TECH   '00000000-0000-0000-0000-0000000000e4'
\set OTHER  '00000000-0000-0000-0000-0000000000e5'

create function zm_test.open_entry() returns uuid language sql security definer as $$ select id from public.ledger_entries where status = 'accrued' limit 1 $$;
create function zm_test.seller_code() returns text language sql security definer as $$
  select code from public.member_ids where kind = 'user' and subject_id = '00000000-0000-0000-0000-0000000000e1' $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select :'SELLER', c.id, l.id, 'Lamp', 'A working table lamp with a new bulb', 150, 'used_good', 'draft', 'approved' from (select id from public.categories where slug = 'electronics' order by id limit 1) c, (select id from public.locations where area = 'Kabulonga' order by id limit 1) l limit 1;
update public.profiles set seller_status = 'active' where id = :'SELLER';
insert into public.listing_images (listing_id, storage_path, position) select id, 'e1/lamp/0.jpg', 0 from public.listings where title = 'Lamp';

-- ===== Off by default: owing money does not block anything =====
select zm_test.act_as_admin();
insert into public.ledger_entries (kind, user_id, amount_zmw, created_at) values ('commission', :'SELLER', 500, now() - interval '40 days');
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'blocked')$q$), 'false', 'not blocked while the limits are off');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'owed_zmw')$q$), '500.00', 'owed amount shown');
update public.listings set status = 'active' where title = 'Lamp';
select zm_test.act_as_admin();
update public.listings set status = 'draft' where title = 'Lamp';

-- ===== Setting the limits =====
select zm_test.act_as(:'OTHER', 'aal2');
select zm_test.expect_error($q$select public.fee_setting_set('fees.debt_limit.zmw', 100, 'trying it out')$q$, 'normal users cannot set the limit');
select zm_test.act_as(:'TECH', 'aal2');
select zm_test.expect_error($q$select public.fee_setting_set('fees.debt_limit.zmw', 9999999, 'too big to be true')$q$, 'limit above the maximum refused');
select zm_test.expect_error($q$select public.fee_setting_set('fees.debt_overdue_days', 1000, 'too big to be true')$q$, 'days above the maximum refused');
select public.fee_setting_set('fees.debt_limit.zmw', 300, 'owner decision');
select public.fee_pay_instructions_set('Send it by MTN MoMo to 0970 000 000 and quote your number.', 'owner decision');
select zm_test.act_as(:'OTHER', 'aal2');
select zm_test.expect_error($q$select public.fee_pay_instructions_set('Pay me', 'trying it out')$q$, 'normal users cannot set the instructions');

-- ===== Over the limit: publishing is refused, other things still work =====
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'blocked')$q$), 'true', 'blocked over the limit');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'pay_instructions')$q$), 'Send it by MTN MoMo to 0970 000 000 and quote your number.', 'instructions shown');
select zm_test.expect_error($q$update public.listings set status = 'active' where title = 'Lamp'$q$, 'publishing refused while over the limit');
update public.listings set description = 'A working table lamp with a brand new bulb' where title = 'Lamp';

-- ===== Paying clears it =====
select zm_test.act_as(:'FIN', 'aal2');
select public.finance_ledger_settle(zm_test.open_entry(), 'collected', 'MTN-77777', null);
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'blocked')$q$), 'false', 'unblocked after paying');
update public.listings set status = 'active' where title = 'Lamp';
select zm_test.act_as_admin();
update public.listings set status = 'draft' where title = 'Lamp';

-- ===== Overdue days =====
select zm_test.act_as(:'TECH', 'aal2');
select public.fee_setting_set('fees.debt_limit.zmw', 0, 'only days now');
select public.fee_setting_set('fees.debt_overdue_days', 30, 'owner decision');
select zm_test.act_as_admin();
insert into public.ledger_entries (kind, user_id, amount_zmw, created_at) values ('commission', :'SELLER', 20, now() - interval '31 days');
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$update public.listings set status = 'active' where title = 'Lamp'$q$, 'publishing refused when a fee is overdue');
select zm_test.act_as_admin();
update public.ledger_entries set created_at = now() - interval '5 days' where status = 'accrued';
select zm_test.act_as(:'SELLER');
update public.listings set status = 'active' where title = 'Lamp';
select zm_test.act_as_admin();
update public.listings set status = 'draft' where title = 'Lamp';

-- ===== One-off charges by finance =====
select zm_test.act_as(:'OTHER', 'aal2');
select zm_test.expect_error(format($q$select public.finance_ledger_charge(%L, 'verification', 50, 'Verified badge')$q$, zm_test.seller_code()), 'normal users cannot charge');
select zm_test.act_as(:'FIN', 'aal1');
select zm_test.expect_error(format($q$select public.finance_ledger_charge(%L, 'verification', 50, 'Verified badge')$q$, zm_test.seller_code()), 'finance needs aal2');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.finance_ledger_charge('USR-999999', 'verification', 50, 'Verified badge')$q$, 'unknown number refused');
select zm_test.expect_error($q$select public.finance_ledger_charge('hello', 'verification', 50, 'Verified badge')$q$, 'not a number refused');
select zm_test.expect_error(format($q$select public.finance_ledger_charge(%L, 'commission', 50, 'Verified badge')$q$, zm_test.seller_code()), 'only verification or shop page');
select zm_test.expect_error(format($q$select public.finance_ledger_charge(%L, 'verification', 0, 'Verified badge')$q$, zm_test.seller_code()), 'zero refused');
select zm_test.expect_error(format($q$select public.finance_ledger_charge(%L, 'verification', 50, '')$q$, zm_test.seller_code()), 'a reason is required');
select public.finance_ledger_charge(zm_test.seller_code(), 'storefront', 75, 'Shop page for December');
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from jsonb_array_elements(public.my_fees() -> 'entries') e where e ->> 'kind' = 'storefront'$q$), '1', 'seller sees the charge');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.audit_logs where action = 'ledger.charge'$q$), '1', 'charge audited');

-- The strict gate is not reachable from the app.
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select * from public.fee_debt_state('00000000-0000-0000-0000-0000000000e1')$q$, 'seller cannot call the gate directly');
select zm_test.act_as_admin();
rollback;
