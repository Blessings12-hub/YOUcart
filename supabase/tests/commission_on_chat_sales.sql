-- Commission for sales agreed in chat (migration 0069).
-- Run against a local or staging database, never production.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/commission_on_chat_sales.sql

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
  ('00000000-0000-0000-0000-0000000000d1', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000d2', 'buyer@example.test',  '{"display_name":"Buyer Bo"}', now()),
  ('00000000-0000-0000-0000-0000000000d4', 'tech@example.test',   '{"display_name":"Tech Tom"}', now());
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000d4', 'tech_admin');
\set SELLER '00000000-0000-0000-0000-0000000000d1'
\set BUYER  '00000000-0000-0000-0000-0000000000d2'
\set TECH   '00000000-0000-0000-0000-0000000000d4'
update public.profiles set seller_status = 'active' where id = :'SELLER';

insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select :'SELLER', c.id, l.id, t.title, 'A good item in working order for sale', 1000, 'used_good', 'draft', 'approved'
    from (select id from public.categories where slug = 'electronics' order by id limit 1) c, (select id from public.locations where area = 'Kabulonga' order by id limit 1) l,
         (values ('Chat sale'), ('No chat sale'), ('Order sale'), ('Chat sale two')) t(title);
insert into public.listing_images (listing_id, storage_path, position) select id, 'd1/' || id || '/0.jpg', 0 from public.listings;
update public.listings set status = 'active';
insert into public.conversations (listing_id, buyer_id, seller_id)
  select id, :'BUYER', :'SELLER' from public.listings where title in ('Chat sale', 'Order sale', 'Chat sale two');
insert into public.messages (conversation_id, sender_id, body)
  select c.id, :'BUYER', 'Is it still available?' from public.conversations c;

create function zm_test.count_entries(p_title text) returns text language sql security definer as $$
  select count(*)::text from public.ledger_entries e join public.listings l on l.id = e.listing_id where l.title = p_title $$;
create function zm_test.count_notes() returns text language sql security definer as $$
  select count(*)::text from public.notifications where type = 'commission_due' $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

-- ===== Switch off: nothing is recorded =====
update public.listings set status = 'sold' where title = 'Chat sale';
select zm_test.expect_equal(zm_test.count_entries('Chat sale'), '0', 'no commission while the switch is off');
update public.listings set status = 'active' where title = 'Chat sale';

-- ===== Switch on =====
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('fees.commission.enabled', true, 'testing');
select public.fee_setting_set('fees.debt_overdue_days', 3, 'testing');
select zm_test.act_as_admin();

update public.listings set status = 'sold' where title = 'Chat sale';
select zm_test.expect_equal(zm_test.count_entries('Chat sale'), '1', 'sold after a chat records commission');
select zm_test.expect_equal(zm_test.q($q$select amount_zmw::text from public.ledger_entries limit 1$q$), '40.00', 'four percent of K1000');
select zm_test.expect_equal(zm_test.count_notes(), '1', 'the seller is told');
select zm_test.expect_equal(zm_test.q($q$select body from public.notifications where type = 'commission_due'$q$),
  'You sold "Chat sale" after a chat on YOUcart. Please pay within 3 days to keep posting new listings.', 'message says 3 days');
select zm_test.expect_equal(zm_test.q($q$select link from public.notifications where type = 'commission_due'$q$), '/fees', 'message opens My fees');

-- Sold, back on sale, sold again: still one charge.
update public.listings set status = 'active' where title = 'Chat sale';
update public.listings set status = 'sold' where title = 'Chat sale';
select zm_test.expect_equal(zm_test.count_entries('Chat sale'), '1', 'never charged twice for one listing');
select zm_test.expect_equal(zm_test.count_notes(), '1', 'told only once');

-- No chat, no charge.
update public.listings set status = 'sold' where title = 'No chat sale';
select zm_test.expect_equal(zm_test.count_entries('No chat sale'), '0', 'no chat, no charge');

-- A sale that went through a YOUcart order is left to the order flow.
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment)
  select id, :'BUYER', :'SELLER', 'Buyer Bo', 'Seller Sam', 'Order sale', 1000, 'completed', 'collection' from public.listings where title = 'Order sale';
update public.listings set status = 'sold' where title = 'Order sale';
select zm_test.expect_equal(zm_test.count_entries('Order sale'), '0', 'order sales are not double charged');

-- Changing a price after the sale does not change what was charged; the amount is taken when it is marked sold.
update public.listings set price_zmw = 2000 where title = 'Chat sale two';
update public.listings set status = 'sold' where title = 'Chat sale two';
select zm_test.expect_equal(zm_test.q($q$select e.amount_zmw::text from public.ledger_entries e join public.listings l on l.id = e.listing_id where l.title = 'Chat sale two'$q$), '80.00', 'amount follows the price when sold');

-- The seller sees it, and after 3 days of not paying cannot publish new listings.
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'blocked')$q$), 'false', 'fine on day zero');
select zm_test.act_as_admin();
update public.ledger_entries set created_at = now() - interval '4 days' where status = 'accrued';
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'blocked')$q$), 'true', 'blocked after 3 days unpaid');
select zm_test.act_as_admin();
rollback;
