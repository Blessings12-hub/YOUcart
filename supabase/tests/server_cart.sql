-- Migration 0060: each person's cart is their own, survives sign-out and sign-in, and nobody else can read or change it.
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
\set L1 '11111111-1111-1111-1111-111111111111'
\set L2 '22222222-2222-2222-2222-222222222222'

select zm_test.act_as_guest();
select zm_test.expect_error($q$select public.cart_get()$q$, 'visitors have no server cart');
select zm_test.act_as(:'A');
select zm_test.expect_equal(public.cart_get()::text, '[]', 'a new cart is empty');
select public.cart_set(format('[{"listingId":"%s","title":"Phone","price":150,"sellerName":"Shop","quantity":2},{"listingId":"%s","title":"Bag","price":40}]', :'L1', :'L2')::jsonb);
select zm_test.expect_equal(jsonb_array_length(public.cart_get())::text, '2', 'both items are saved');
select zm_test.expect_equal((public.cart_get() -> 0 ->> 'quantity'), '2', 'quantity is kept');
-- Signing out and in again changes nothing: the cart is on the server.
select zm_test.act_as_guest();
select zm_test.act_as(:'A');
select zm_test.expect_equal(jsonb_array_length(public.cart_get())::text, '2', 'the cart is still there after signing in again');
-- Another account on the same phone sees none of it.
select zm_test.act_as(:'B');
select zm_test.expect_equal(public.cart_get()::text, '[]', 'a different account has its own empty cart');
select public.cart_set(format('[{"listingId":"%s","title":"Other","price":10}]', :'L1')::jsonb);
select zm_test.act_as(:'A');
select zm_test.expect_equal(jsonb_array_length(public.cart_get())::text, '2', 'the other account changing its cart does not touch this one');
select zm_test.expect_equal((public.cart_get() -> 0 ->> 'title'), 'Phone', 'titles are not mixed up');
-- Removing one item
select public.cart_remove_item(:'L1');
select zm_test.expect_equal(jsonb_array_length(public.cart_get())::text, '1', 'removing an item removes only that one');
-- Rules
select zm_test.expect_error($q$select public.cart_set('{"a":1}'::jsonb)$q$, 'the cart must be a list');
select zm_test.expect_error(format($q$select public.cart_set(%L::jsonb)$q$, (select jsonb_agg(jsonb_build_object('listingId', gen_random_uuid())) from generate_series(1, 31))::text), 'more than 30 items are refused');
select public.cart_set('[{"listingId":"not-a-uuid"},{"listingId":"11111111-1111-1111-1111-111111111111","quantity":99999,"title":"Capped"}]'::jsonb);
select zm_test.expect_equal(jsonb_array_length(public.cart_get())::text, '1', 'a damaged entry is skipped');
select zm_test.expect_equal((public.cart_get() -> 0 ->> 'quantity'), '1000', 'quantity is capped');
select zm_test.expect_error($q$select * from public.cart_items$q$, 'the table is closed to the app');
-- Deleting the account deletes the cart
select public.account_delete('testing');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.cart_items where user_id = '00000000-0000-0000-0000-00000000000a'$z$), '0', 'deleting an account deletes its cart');
rollback;
