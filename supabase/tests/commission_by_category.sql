-- Commission by category (migration 0094). Run against a local or staging database, never production.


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
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'seller@example.test', '{"display_name":"Seller"}', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'tech@example.test', '{"display_name":"Tech"}', now());
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000a2', 'tech_admin');

create temp table zm_l (name text primary key, id uuid);
grant all on zm_l to anon, authenticated, service_role;
do $$
declare cat1 int; cat2 int; loc int; cnd public.item_condition; l1 uuid; l2 uuid;
begin
  select id into cat1 from public.categories where parent_id is null order by id limit 1;
  select id into cat2 from public.categories where parent_id is null and id <> cat1 order by id limit 1;
  select id into loc from public.locations limit 1;
  select e.enumlabel::public.item_condition into cnd from pg_enum e join pg_type t on t.oid = e.enumtypid where t.typname = 'item_condition' limit 1;
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  values ('00000000-0000-0000-0000-0000000000a1', cat1, loc, 'Rated thing', 'x', 1000, cnd, 'draft', 'pending') returning id into l1;
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  values ('00000000-0000-0000-0000-0000000000a1', cat2, loc, 'Plain thing', 'x', 1000, cnd, 'draft', 'pending') returning id into l2;
  insert into zm_l values ('one', l1), ('two', l2);
  create temp table zm_c as select cat1 as c1, cat2 as c2;
  grant all on zm_c to authenticated;
end $$;

-- No category rate yet: the flat percent applies.
select zm_test.expect_equal((select commission_pct::text from public.fee_amounts(1000, true, false, (select id from zm_l where name = 'one'))), '4', 'flat percent when no category rate');

-- Only a technical admin sets a rate, with a reason, from 0 to 10.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_error($$select public.commission_rate_set((select c1 from zm_c), 2, 'trying it on')$$, 'a seller cannot set a rate');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2', 'aal2');
select zm_test.expect_error($$select public.commission_rate_set((select c1 from zm_c), 12, 'too high')$$, 'above 10 is refused');
select zm_test.expect_error($$select public.commission_rate_set((select c1 from zm_c), 2, '')$$, 'a reason is needed');
select public.commission_rate_set((select c1 from zm_c), 2.5, 'Lower rate for this category');
select zm_test.expect_equal((select count(*)::text from public.commission_rates_list()), '1', 'the rate is listed');
select zm_test.act_as_guest();
select zm_test.expect_error($$select * from public.commission_rates_list()$$, 'guests cannot list rates');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_error($$select * from public.commission_rates_list()$$, 'sellers cannot list rates');
reset role;

-- The category rate applies to that category only; the other keeps the flat percent.
select zm_test.expect_equal((select commission_pct::text from public.fee_amounts(1000, true, false, (select id from zm_l where name = 'one'))), '2.50', 'category rate applies');
select zm_test.expect_equal((select commission_zmw::text from public.fee_amounts(1000, true, false, (select id from zm_l where name = 'one'))), '25.00', 'and gives the right amount');
select zm_test.expect_equal((select commission_pct::text from public.fee_amounts(1000, true, false, (select id from zm_l where name = 'two'))), '4', 'other categories keep the flat percent');

-- Removing the rate goes back to the flat percent.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2', 'aal2');
select public.commission_rate_set((select c1 from zm_c), null, 'Back to the flat rate');
reset role;
select zm_test.expect_equal((select commission_pct::text from public.fee_amounts(1000, true, false, (select id from zm_l where name = 'one'))), '4', 'removed rate falls back');

select 'Commission by category checks passed' as result;
rollback;
