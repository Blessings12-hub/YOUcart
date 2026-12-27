-- Delivery department milestone 3: three-party pricing, delivery rates, allocation snapshot, who may change what.
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal2') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.claims(p_user uuid) returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true); end $$;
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
  ('00000000-0000-0000-0000-0000000000e1', 'tech@example.test', '{"display_name":"Tech"}', now()),
  ('00000000-0000-0000-0000-0000000000e2', 'dadmin@example.test', '{"display_name":"Delivery Admin"}', now()),
  ('00000000-0000-0000-0000-0000000000e3', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000e4', 'buyer@example.test', '{"display_name":"Buyer Bo"}', now()),
  ('00000000-0000-0000-0000-0000000000e5', 'seller2@example.test', '{"display_name":"Seller Two"}', now()),
  ('00000000-0000-0000-0000-0000000000e6', 'fin@example.test', '{"display_name":"Fin"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000e1', 'tech_admin'), ('00000000-0000-0000-0000-0000000000e6', 'finance');
insert into public.delivery_admins (user_id) values ('00000000-0000-0000-0000-0000000000e2');
update public.platform_settings set value = '1' where key in ('delivery.department.enabled', 'delivery.pricing.enabled');
update public.platform_settings set value = '1000' where key like 'rate_limit.%.max';
select id::text as loc1 from public.locations order by id limit 1 \gset
select id::text as loc2 from public.locations order by id offset 1 limit 1 \gset
select id::text as catid from public.categories where slug = 'electronics' \gset

-- Settings are plain numbers entered by staff (flat commission 10 percent, as the owner's example; never fixed in code).
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select public.fee_setting_set('fees.commission.percent', 10, 'pricing test');
select zm_test.expect_error($$select public.pricing_setting_set('pricing.commission.fixed_zmw', 5, '')$$, 'no reason');
select zm_test.expect_error($$select public.pricing_setting_set('fees.commission.percent', 5, 'wrong key here')$$, 'wrong key');
select zm_test.expect_error($$select public.pricing_setting_set('pricing.min_order_zmw', -1, 'negative amount')$$, 'negative');

-- Zones and rates: delivery administrator only.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e2', 'aal2');
select public.delivery_zone_save(null, 'Central', true) as z1 \gset
select set_config('zm.z1', :'z1', false);
select public.delivery_zone_set_locations(current_setting('zm.z1')::uuid, array[:loc1::int]);
select zm_test.expect_error($$select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', 30, '')$$, 'rate without reason');
select zm_test.expect_error($$select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', -5, 'negative rate')$$, 'negative rate');
select zm_test.expect_error($$select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'spaceship', 5, 'bad vehicle')$$, 'bad vehicle');
select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', 30, 'test rate card');
select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'van', 90, 'test rate card');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', 1, 'seller lowering rate')$$, 'seller changing rate');
select zm_test.expect_error($$select public.delivery_zone_save(null, 'Sneaky', true)$$, 'seller adding zone');
select zm_test.expect_error($$select public.pricing_override_set('seller', '00000000-0000-0000-0000-0000000000e3', 0, 0, 0, 0, 'give myself free')$$, 'seller changing own commission');
select zm_test.expect_denied($$select * from public.delivery_rates$$, 'reading rates directly');
select zm_test.expect_denied($$update public.listing_pricing set net_zmw = 1$$, 'writing pricing directly');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e2', 'aal2');
select zm_test.expect_error($$select public.pricing_override_set('seller', '00000000-0000-0000-0000-0000000000e3', 0, 0, 0, 0, 'delivery admin tries')$$, 'delivery admin changing commission');

-- The pure calculation: the owner's example. Seller wants 100 net, commission 10, delivery 30.
select zm_test.claims('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'free_inclusive')) ->> 'customer_total_zmw', '140.00', 'free inclusive total');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'free_inclusive')) ->> 'seller_receives_zmw', '100.00', 'seller keeps net');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'free_inclusive')) ->> 'commission_zmw', '10.00', 'commission');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'free_inclusive')) ->> 'delivery_company_zmw', '30', 'delivery share');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'free_inclusive')) ->> 'free_delivery', 'true', 'free delivery label');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'buyer_pays')) ->> 'free_delivery', 'false', 'no free label when buyer pays');
-- Collection: no delivery allocation at all, in every mode.
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'collection', 30, 'free_inclusive')) ->> 'customer_total_zmw', '110.00', 'collection total');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'collection', 30, 'buyer_pays')) ->> 'delivery_company_zmw', '0', 'collection pays no delivery allocation');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'collection', 30, 'seller_sponsored')) ->> 'seller_receives_zmw', '100.00', 'collection never charges seller for delivery');
-- Sponsored delivery: the company still gets paid.
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'seller_sponsored')) ->> 'customer_total_zmw', '110.00', 'seller sponsored buyer total');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'seller_sponsored')) ->> 'seller_receives_zmw', '70.00', 'seller pays the delivery');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'seller_sponsored')) ->> 'delivery_company_zmw', '30', 'company still paid when seller sponsors');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'youcart_sponsored')) ->> 'customer_total_zmw', '110.00', 'youcart sponsored buyer total');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'youcart_sponsored')) ->> 'subsidy_funded_by', 'youcart', 'subsidy funder recorded');
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 0, 0, 0, 'delivery', 30, 'youcart_sponsored')) ->> 'commission_zmw', '10.00', 'commission unaffected by youcart subsidy');
select zm_test.expect_error($$select public.pricing_calc(20, 1, 10, 0, 0, 0, 'delivery', 30, 'seller_sponsored')$$, 'delivery dearer than the seller earns');
-- Fixed, min, max, quantity and rounding.
select zm_test.expect_equal((public.pricing_calc(100, 1, 10, 2.5, 0, 0, 'collection', 0, 'buyer_pays')) ->> 'commission_zmw', '12.50', 'percent plus fixed');
select zm_test.expect_equal((public.pricing_calc(10, 1, 10, 0, 3, 0, 'collection', 0, 'buyer_pays')) ->> 'commission_zmw', '3.00', 'minimum commission');
select zm_test.expect_equal((public.pricing_calc(1000, 1, 10, 0, 0, 50, 'collection', 0, 'buyer_pays')) ->> 'commission_zmw', '50.00', 'maximum commission');
select zm_test.expect_equal((public.pricing_calc(100, 3, 10, 0, 0, 0, 'delivery', 30, 'buyer_pays')) ->> 'customer_total_zmw', '360.00', 'quantity three, one delivery allocation');
select zm_test.expect_equal((public.pricing_calc(33.33, 1, 7, 0, 0, 0, 'collection', 0, 'buyer_pays')) ->> 'commission_zmw', '2.33', 'rounding to ngwee');
select zm_test.expect_error($$select public.pricing_calc(0, 1, 10, 0, 0, 0, 'collection', 0, 'buyer_pays')$$, 'zero net');
select zm_test.expect_error($$select public.pricing_calc(10, 1, 10, 0, 0, 0, 'pigeon', 0, 'buyer_pays')$$, 'unknown fulfilment');
select zm_test.expect_error($$select public.pricing_calc(10, 1, 10, 0, 0, 0, 'delivery', 5, 'bogus')$$, 'unknown mode');
-- Every mode adds up (the table check would also refuse a bad row).
do $$ declare m text; c jsonb; begin
  foreach m in array array['buyer_pays','free_inclusive','seller_sponsored','youcart_sponsored'] loop
    c := public.pricing_calc(87.5, 4, 6.5, 1, 0, 0, 'delivery', 42.25, m);
    if (c->>'customer_total_zmw')::numeric + (case when c->>'subsidy_funded_by' = 'youcart' then (c->>'subsidy_zmw')::numeric else 0 end)
       <> (c->>'seller_receives_zmw')::numeric + (c->>'commission_zmw')::numeric + (c->>'delivery_company_zmw')::numeric then
      raise exception 'Money does not add up in mode %', m;
    end if;
  end loop;
end $$;

-- Rule precedence: business over seller over category over flat.
select zm_test.act_as_admin();
insert into public.businesses (id, owner_id, name, slug, description) values ('20000000-0000-0000-0000-00000000000e', '00000000-0000-0000-0000-0000000000e3', 'Sam Shop', 'sam-shop', 'x');
select zm_test.claims('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_equal((public.pricing_rules_for('00000000-0000-0000-0000-0000000000e3', null, :catid::int)) ->> 'percent_source', 'flat', 'flat rate by default');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select public.pricing_override_set('seller', '00000000-0000-0000-0000-0000000000e3', 8, null, null, null, 'negotiated rate');
select public.pricing_override_set('business', '20000000-0000-0000-0000-00000000000e', 6, 1, null, null, 'shop agreement');
select zm_test.claims('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_equal((public.pricing_rules_for('00000000-0000-0000-0000-0000000000e3', null, :catid::int)) ->> 'percent', '8.00', 'seller arrangement');
select zm_test.expect_equal((public.pricing_rules_for('00000000-0000-0000-0000-0000000000e3', '20000000-0000-0000-0000-00000000000e', :catid::int)) ->> 'percent', '6.00', 'business arrangement beats seller');
select zm_test.expect_equal((public.pricing_rules_for('00000000-0000-0000-0000-0000000000e3', '20000000-0000-0000-0000-00000000000e', :catid::int)) ->> 'fixed_zmw', '1.00', 'business fixed amount');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select public.pricing_override_set('seller', '00000000-0000-0000-0000-0000000000e3', 10, null, null, null, 'back to flat 10');
select public.pricing_override_set('business', '20000000-0000-0000-0000-00000000000e', 10, null, null, null, 'back to flat 10');

-- Preview (what the seller sees before publishing).
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_equal((public.pricing_preview(100, :catid::int, null, 'free_inclusive', :loc1::int, 'motorbike') -> 'delivery' ->> 'customer_total_zmw'), '140.00', 'preview delivered price');
select zm_test.expect_equal((public.pricing_preview(100, :catid::int, null, 'free_inclusive', :loc1::int, 'motorbike') -> 'collection' ->> 'customer_total_zmw'), '110.00', 'preview collection price');
select zm_test.expect_equal((public.pricing_preview(100, :catid::int, null, 'free_inclusive', :loc2::int, 'motorbike') ->> 'delivery_available'), 'false', 'town without a zone');
select zm_test.expect_equal((public.pricing_preview(100, :catid::int, null, 'free_inclusive', :loc1::int, 'bicycle') ->> 'delivery_available'), 'false', 'vehicle without a rate');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e5');
select zm_test.expect_error($$select public.pricing_preview(100, 1, '20000000-0000-0000-0000-00000000000e', 'buyer_pays')$$, 'preview for someone else business');
select zm_test.act_as_admin();
update public.platform_settings set value = '0' where key = 'delivery.pricing.enabled';
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.pricing_preview(100, 1, null, 'buyer_pays')$$, 'preview while switched off');
select zm_test.act_as_admin();
update public.platform_settings set value = '1' where key = 'delivery.pricing.enabled';

-- A listing, an order with a typed delivery fee, and a legacy order for comparison.
select set_config('zm.l1', gen_random_uuid()::text, false), set_config('zm.l2', gen_random_uuid()::text, false);
insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select current_setting('zm.l1')::uuid, '00000000-0000-0000-0000-0000000000e3', :catid::int, :loc1::int, 'Priced item', 'Engine priced item here', 100, 'used_good', 'draft', 'approved';
insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select current_setting('zm.l2')::uuid, '00000000-0000-0000-0000-0000000000e3', :catid::int, :loc1::int, 'Legacy item', 'Old style priced item', 100, 'used_good', 'draft', 'approved';
insert into public.listing_images (listing_id, storage_path, position) values (current_setting('zm.l1')::uuid, 'x/l1.jpg', 0), (current_setting('zm.l2')::uuid, 'x/l2.jpg', 0);
update public.listings set status = 'active' where id in (current_setting('zm.l1')::uuid, current_setting('zm.l2')::uuid);
select zm_test.act_as('00000000-0000-0000-0000-0000000000e5');
select zm_test.expect_error($$select public.listing_pricing_set(current_setting('zm.l1')::uuid, 100, 'free_inclusive', 'motorbike')$$, 'someone else pricing my listing');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.listing_pricing_set(current_setting('zm.l1')::uuid, 100, 'free_inclusive', 'spaceship')$$, 'bad vehicle');
select public.listing_pricing_set(current_setting('zm.l1')::uuid, 100, 'free_inclusive', 'motorbike');
select zm_test.act_as_admin();
select zm_test.expect_equal((select price_zmw::text from public.listings where id = current_setting('zm.l1')::uuid), '110.00', 'server set the public price');
update public.listings set moderation_status = 'approved', status = 'active' where id in (current_setting('zm.l1')::uuid, current_setting('zm.l2')::uuid);
insert into public.listing_stock (listing_id, business_id, quantity) values (current_setting('zm.l1')::uuid, '20000000-0000-0000-0000-00000000000e', 20);
update public.platform_settings set value = '1' where key = 'fees.commission.enabled';

insert into public.orders (id, listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
values (gen_random_uuid(), current_setting('zm.l1')::uuid, '00000000-0000-0000-0000-0000000000e4', '00000000-0000-0000-0000-0000000000e3', 'Buyer Bo', 'Seller Sam', 'Priced item', 110, 'requested', 'delivery', 'Plot 9', :loc1::int);
select id::text as o1 from public.orders where listing_id = current_setting('zm.l1')::uuid and buyer_id = '00000000-0000-0000-0000-0000000000e4' \gset
select set_config('zm.o1', :'o1', false);
-- The seller tries to type a tiny delivery fee. The server ignores it and uses the rate card.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select public.confirm_order(current_setting('zm.o1')::uuid, 1);
select zm_test.act_as_admin();
select zm_test.expect_equal((select delivery_fee_zmw::text from public.orders where id = current_setting('zm.o1')::uuid), '30.00', 'seller typed fee is ignored');
select zm_test.expect_equal((select customer_total_zmw::text from public.order_allocations where order_id = current_setting('zm.o1')::uuid), '140.00', 'allocation total');
select zm_test.expect_equal((select total_zmw::text from public.orders where id = current_setting('zm.o1')::uuid), '140.00', 'order total equals allocation total');
select zm_test.expect_equal((select concat_ws('/', seller_receives_zmw, commission_zmw, delivery_company_zmw) from public.order_allocations where order_id = current_setting('zm.o1')::uuid), '100.00/10.00/30.00', 'the three shares');
select zm_test.expect_equal((select count(*)::text from public.order_fee_snapshots where order_id = current_setting('zm.o1')::uuid), '0', 'old commission is not charged on top');
-- Frozen: nobody can change the record, and a later rate change does not touch it.
select zm_test.expect_error($$update public.order_allocations set commission_zmw = 0$$, 'editing allocation');
select zm_test.expect_error($$delete from public.order_allocations$$, 'deleting allocation');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e2', 'aal2');
select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', 99, 'rate went up later');
select zm_test.act_as_admin();
select zm_test.expect_equal((select delivery_company_zmw::text from public.order_allocations where order_id = current_setting('zm.o1')::uuid), '30.00', 'history unchanged by new rates');
select zm_test.expect_equal((select rules ->> 'delivery_rate_zmw' from public.order_allocations where order_id = current_setting('zm.o1')::uuid), '30.00', 'rate snapshot kept');
-- Who sees what.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e4');
select zm_test.expect_equal((public.order_allocation_view(current_setting('zm.o1')::uuid) ? 'commission_zmw')::text, 'false', 'buyer does not see commission');
select zm_test.expect_equal((public.order_allocation_view(current_setting('zm.o1')::uuid) ->> 'free_delivery'), 'true', 'buyer sees Free delivery');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_equal((public.order_allocation_view(current_setting('zm.o1')::uuid) ->> 'seller_receives_zmw'), '100.00', 'seller sees expected earnings');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e5');
select zm_test.expect_error($$select public.order_allocation_view(current_setting('zm.o1')::uuid)$$, 'stranger seeing allocation');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e6', 'aal2');
select zm_test.expect_equal((public.order_allocation_view(current_setting('zm.o1')::uuid) ->> 'delivery_company_zmw'), '30.00', 'finance sees full allocation');
-- Back to 30 for the next checks.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e2', 'aal2');
select public.delivery_rate_set(current_setting('zm.z1')::uuid, 'motorbike', 30, 'reset for tests');

-- Town without a zone: confirming is refused, nothing is half done.
select zm_test.act_as_admin();
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
values (current_setting('zm.l1')::uuid, '00000000-0000-0000-0000-0000000000e5', '00000000-0000-0000-0000-0000000000e3', 'Buyer Bo', 'Seller Sam', 'Priced item', 110, 'requested', 'delivery', 'Far away', :loc2::int);
select id::text as o2 from public.orders where listing_id = current_setting('zm.l1')::uuid and delivery_location_id = :loc2::int \gset
select set_config('zm.o2', :'o2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.confirm_order(current_setting('zm.o2')::uuid, 0)$$, 'delivery to a town with no zone');
-- Listing price changed after the order was placed: refused.
select zm_test.act_as_admin();
select zm_test.expect_equal((select status::text from public.orders where id = current_setting('zm.o2')::uuid), 'requested', 'refused order stays requested');
update public.orders set delivery_location_id = :loc1::int, item_price_zmw = 105 where id = current_setting('zm.o2')::uuid;
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.confirm_order(current_setting('zm.o2')::uuid, 0)$$, 'stale price');
-- Minimum order.
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select public.pricing_setting_set('pricing.min_order_zmw', 500, 'test minimum order');
select zm_test.act_as_admin();
update public.orders set item_price_zmw = 110 where id = current_setting('zm.o2')::uuid;
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select zm_test.expect_error($$select public.confirm_order(current_setting('zm.o2')::uuid, 0)$$, 'below minimum order');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e1', 'aal2');
select public.pricing_setting_set('pricing.min_order_zmw', 0, 'minimum off again');
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select public.confirm_order(current_setting('zm.o2')::uuid, 0);

-- A listing without engine pricing behaves exactly as before: the seller's typed fee stands, no allocation.
select zm_test.act_as_admin();
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
values (current_setting('zm.l2')::uuid, '00000000-0000-0000-0000-0000000000e4', '00000000-0000-0000-0000-0000000000e3', 'Buyer Bo', 'Seller Sam', 'Legacy item', 100, 'requested', 'delivery', 'Plot 9', :loc2::int);
select id::text as o3 from public.orders where listing_id = current_setting('zm.l2')::uuid \gset
select set_config('zm.o3', :'o3', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select public.confirm_order(current_setting('zm.o3')::uuid, 12);
select zm_test.act_as_admin();
select zm_test.expect_equal((select delivery_fee_zmw::text from public.orders where id = current_setting('zm.o3')::uuid), '12.00', 'old listing keeps seller typed fee');
select zm_test.expect_equal((select count(*)::text from public.order_allocations where order_id = current_setting('zm.o3')::uuid), '0', 'old listing has no allocation');
select zm_test.expect_equal((select count(*)::text from public.order_fee_snapshots where order_id = current_setting('zm.o3')::uuid), '1', 'old commission rules still apply to old listings');

-- Switched off: even a priced listing falls back to the old way.
update public.platform_settings set value = '0' where key = 'delivery.pricing.enabled';
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
values (current_setting('zm.l1')::uuid, '00000000-0000-0000-0000-0000000000e6', '00000000-0000-0000-0000-0000000000e3', 'Buyer Bo', 'Seller Sam', 'Priced item', 110, 'requested', 'delivery', 'Plot 9', :loc1::int);
select id::text as o4 from public.orders where listing_id = current_setting('zm.l1')::uuid and buyer_id = '00000000-0000-0000-0000-0000000000e6' \gset
select set_config('zm.o4', :'o4', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000e3');
select public.confirm_order(current_setting('zm.o4')::uuid, 7);
select zm_test.act_as_admin();
select zm_test.expect_equal((select delivery_fee_zmw::text from public.orders where id = current_setting('zm.o4')::uuid), '7.00', 'switch off means old behaviour');
do $$ begin raise notice 'PASS: delivery pricing m3'; end $$;
rollback;
