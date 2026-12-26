-- Feature switches and fees (0042), live tracking and partner delivery (0043), ad campaigns and seller plans (0044).
-- Run against a local or staging database, never production:
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/money_switches.sql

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
  ('00000000-0000-0000-0000-0000000000f1', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000f2', 'buyer@example.test',  '{"display_name":"Buyer Bo"}', now()),
  ('00000000-0000-0000-0000-0000000000f3', 'fin@example.test',    '{"display_name":"Fin Fay"}', now()),
  ('00000000-0000-0000-0000-0000000000f4', 'tech@example.test',   '{"display_name":"Tech Tom"}', now()),
  ('00000000-0000-0000-0000-0000000000f5', 'other@example.test',  '{"display_name":"Other Olu"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000f3', 'finance'),
  ('00000000-0000-0000-0000-0000000000f4', 'tech_admin');
\set SELLER '00000000-0000-0000-0000-0000000000f1'
\set BUYER  '00000000-0000-0000-0000-0000000000f2'
\set FIN    '00000000-0000-0000-0000-0000000000f3'
\set TECH   '00000000-0000-0000-0000-0000000000f4'
\set OTHER  '00000000-0000-0000-0000-0000000000f5'

create function zm_test.order_id() returns uuid language sql security definer as $$ select id from public.orders where item_title = 'Chair' $$;
create function zm_test.delivery_id() returns uuid language sql security definer as $$ select id from public.deliveries where status not in ('cancelled', 'failed') limit 1 $$;
create function zm_test.entry_id(p_kind text) returns uuid language sql security definer as $$ select id from public.ledger_entries where kind = p_kind and status = 'accrued' limit 1 $$;
create function zm_test.camp_id() returns uuid language sql security definer as $$ select id from public.ad_campaigns limit 1 $$;
create function zm_test.sub_id() returns uuid language sql security definer as $$ select id from public.seller_plan_subscriptions where status = 'requested' limit 1 $$;
create function zm_test.pin() returns text language sql security definer as $$ select p.pin from public.delivery_pins p join public.deliveries d on d.id = p.delivery_id where d.status not in ('cancelled', 'failed') limit 1 $$;
create function zm_test.chair_id() returns uuid language sql security definer as $$ select id from public.listings where title = 'Chair' $$;
create function zm_test.promo_id() returns uuid language sql security definer as $$ select id from public.promotion_requests limit 1 $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

-- ===== Everything is off by default =====
select zm_test.act_as_guest();
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from jsonb_each_text(public.feature_flags()) where value = 'true' and key not like 'region.%'$q$), '0', 'every money and delivery switch starts off');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from jsonb_each_text(public.feature_flags()) where key not like 'region.%'$q$), '13', 'thirteen money and delivery switches are listed (three delivery department switches added in 0099)');
select zm_test.act_as_admin();

-- ===== Flipping switches =====
select zm_test.act_as(:'OTHER', 'aal2');
select zm_test.expect_error($q$select public.feature_switch_set('fees.commission.enabled', true, 'trying it out')$q$, 'normal users cannot flip');
select zm_test.expect_error($q$select public.feature_switches_status()$q$, 'normal users cannot read the switch panel');
select zm_test.act_as(:'TECH', 'aal1');
select zm_test.expect_error($q$select public.feature_switch_set('fees.commission.enabled', true, 'trying it out')$q$, 'staff need aal2');
select zm_test.act_as(:'TECH', 'aal2');
select zm_test.expect_error($q$select public.feature_switch_set('made.up', true, 'trying it out')$q$, 'unknown switch refused');
select zm_test.expect_error($q$select public.feature_switch_set('fees.commission.enabled', true, '')$q$, 'a reason is required');
select zm_test.expect_equal(zm_test.q($q$select jsonb_array_length(public.feature_switches_status())::text$q$), '23', 'panel lists 13 switches and 10 provinces');
select zm_test.expect_error($q$select public.fee_setting_set('fees.commission.percent', 40, 'typo check')$q$, 'commission above 10 percent refused');
select zm_test.expect_error($q$select public.fee_setting_set('payments.enabled', 1, 'sneaky')$q$, 'only fee settings can be set here');
select public.fee_setting_set('fees.commission.percent', 4, 'owner decision');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.audit_logs where action = 'fee_setting.set'$q$), '1', 'fee change audited');

-- ===== Fees are zero while off =====
insert into public.saved_addresses (user_id, label, kind, location_id, street)
  select :'BUYER', 'Home', 'both', id, 'Plot 9' from public.locations limit 1;
insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select :'SELLER', c.id, l.id, 'Chair', 'A solid wooden chair for the kitchen table', 1000, 'used_good', 'draft', 'approved' from (select id from public.categories where slug = 'electronics' order by id limit 1) c, (select id from public.locations where area = 'Kabulonga' order by id limit 1) l limit 1;
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address)
  select id, :'BUYER', :'SELLER', 'Buyer Bo', 'Seller Sam', 'Chair', 1000, 'requested', 'delivery', 'Plot 9, Kabwe' from public.listings where title = 'Chair';
select zm_test.act_as(:'BUYER');
select zm_test.expect_equal(zm_test.q($q$select (public.order_fee_quote(zm_test.order_id()) ->> 'service_fee_zmw')$q$), '0', 'no buyer fee while off');
select zm_test.act_as(:'OTHER');
select zm_test.expect_error($q$select public.order_fee_quote(zm_test.order_id())$q$, 'a stranger cannot see the quote');
select zm_test.act_as_admin();
update public.orders set status = 'confirmed' where item_title = 'Chair';
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.order_fee_snapshots$q$), '0', 'no snapshot while off');

-- ===== Turn fees on: snapshot at confirmation, ledger at completion =====
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('fees.commission.enabled', true, 'testing');
select public.feature_switch_set('fees.buyer_service.enabled', true, 'testing');
select zm_test.act_as_admin();
update public.orders set status = 'requested' where item_title = 'Chair';
update public.orders set status = 'confirmed' where item_title = 'Chair';
select zm_test.expect_equal(zm_test.q($q$select commission_zmw::text || '/' || buyer_fee_zmw::text from public.order_fee_snapshots$q$), '40.00/20.00', '4 percent commission, 2 percent buyer fee on K1000');
-- A later change of percentage does not touch an agreed order.
update public.platform_settings set value = '5' where key = 'fees.commission.percent';
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.order_fee_quote(zm_test.order_id()) ->> 'you_keep_zmw')$q$), '960.00', 'seller sees the agreed commission');
select zm_test.act_as(:'BUYER');
select zm_test.expect_equal(zm_test.q($q$select (public.order_fee_quote(zm_test.order_id()) ->> 'total_zmw')$q$), '1020.00', 'buyer total includes the service fee');
select zm_test.act_as_admin();
update public.platform_settings set value = '4' where key = 'fees.commission.percent';
update public.orders set status = 'completed', completed_at = now() where item_title = 'Chair';
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.ledger_entries where status = 'accrued'$q$), '2', 'two ledger entries owed');
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select (public.my_fees() ->> 'owed_zmw')$q$), '40.00', 'seller sees only their commission');
select zm_test.expect_error($q$select * from public.ledger_entries$q$, 'the ledger table is closed');
select zm_test.expect_error($q$select public.finance_ledger_list()$q$, 'sellers are not finance');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.finance_ledger_settle(zm_test.entry_id('commission'), 'collected', '', null)$q$, 'collecting needs a reference');
select zm_test.expect_error($q$select public.finance_ledger_settle(zm_test.entry_id('commission'), 'waived', null, null)$q$, 'waiving needs a reason');
select public.finance_ledger_settle(zm_test.entry_id('commission'), 'collected', 'MTN-12345', null);
select zm_test.expect_error($q$select public.finance_ledger_settle(zm_test.entry_id('commission'), 'collected', 'MTN-12345', null)$q$, 'already-settled entry is gone from the open list');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from jsonb_array_elements(public.finance_ledger_summary(30))$q$), '2', 'summary has a row per kind and status');
select zm_test.act_as_admin();
-- Same order completing twice cannot double-charge.
update public.orders set status = 'disputed' where item_title = 'Chair';
update public.orders set status = 'completed' where item_title = 'Chair';
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.ledger_entries$q$), '2', 'no duplicate ledger entries');

-- ===== Live tracking: off, then on =====
update public.orders set status = 'confirmed', handed_over_at = null where item_title = 'Chair';
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.delivery_partner_request(zm_test.order_id(), 'Market')$q$, 'partner delivery is off');
select public.delivery_start(zm_test.order_id(), 'Soweto Market', 'Joseph');
select public.delivery_set_status(zm_test.delivery_id(), 'picked_up');
select zm_test.expect_error($q$select public.delivery_track_push(zm_test.delivery_id(), -15.4, 28.3, 10)$q$, 'tracking is off');
select zm_test.act_as(:'BUYER');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_view(zm_test.order_id()) ->> 'enabled')$q$), 'false', 'view says off');
select zm_test.expect_error($q$select * from public.delivery_locations$q$, 'points are not readable directly');
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('delivery.live_tracking.enabled', true, 'testing');
select zm_test.act_as(:'OTHER');
select zm_test.expect_error($q$select public.delivery_track_push(zm_test.delivery_id(), -15.4, 28.3, 10)$q$, 'a stranger cannot send points');
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.delivery_track_push(zm_test.delivery_id(), 51.5, -0.1, 10)$q$, 'a point outside Zambia is refused');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_push(zm_test.delivery_id(), -15.4167, 28.2833, 12) ->> 'saved')$q$), 'true', 'first point saved');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_push(zm_test.delivery_id(), -15.4170, 28.2840, 12) ->> 'saved')$q$), 'false', 'a second point within 5 seconds is skipped');
select zm_test.act_as(:'BUYER');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_view(zm_test.order_id()) -> 'last' ->> 'lat')$q$), '-15.4167', 'buyer sees the last point');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_view(zm_test.order_id()) ->> 'stale')$q$), 'false', 'fresh point is not stale');
select zm_test.act_as(:'OTHER');
select zm_test.expect_error($q$select public.delivery_track_view(zm_test.order_id())$q$, 'a stranger cannot watch');
select zm_test.act_as_admin();
update public.delivery_locations set recorded_at = now() - interval '10 minutes';
select zm_test.act_as(:'BUYER');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_view(zm_test.order_id()) ->> 'stale')$q$), 'true', 'old point is marked stale');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($q$select public.delivery_locations_purge(7)::text$q$), '0', 'recent points are kept');
update public.delivery_locations set recorded_at = now() - interval '30 days';
select zm_test.expect_equal(zm_test.q($q$select public.delivery_locations_purge(7)::text$q$), '1', 'old points are deleted');
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.delivery_locations_purge(7)$q$, 'only the server can purge');
select public.delivery_cancel(zm_test.delivery_id(), 'test over');

-- ===== Partner delivery =====
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('delivery.partner.enabled', true, 'testing');
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.delivery_partner_request(zm_test.order_id(), '')$q$, 'pickup place needed');
select public.delivery_partner_request(zm_test.order_id(), 'Soweto Market');
select zm_test.expect_equal(zm_test.q($q$select provider::text || '/' || status::text from public.deliveries where status not in ('cancelled', 'failed')$q$), 'partner/requested', 'partner delivery created');
select zm_test.expect_error($q$select public.delivery_partner_update(zm_test.delivery_id(), 'assigned', null, null, null)$q$, 'users cannot act as the partner');
select zm_test.act_as_admin();
set local role service_role;
select public.delivery_partner_update(zm_test.delivery_id(), 'assigned', 'Rider on the way to pick up', null, 'Moses');
select zm_test.expect_error($q$select public.delivery_partner_update(zm_test.delivery_id(), 'assigned', null, null, null)$q$, 'steps cannot go back');
select zm_test.expect_error($q$select public.delivery_partner_update(zm_test.delivery_id(), 'delivered', null, '0000', null)$q$, 'cannot deliver before pickup');
select public.delivery_partner_update(zm_test.delivery_id(), 'picked_up', null, null, null);
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_track_push_partner(zm_test.delivery_id(), -15.4, 28.3, 8) ->> 'saved')$q$), 'true', 'partner can send a point');
select public.delivery_partner_eta(zm_test.delivery_id(), now() + interval '30 minutes');
select zm_test.expect_error($q$select public.delivery_partner_eta(zm_test.delivery_id(), now() + interval '30 days')$q$, 'silly ETA refused');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_partner_update(zm_test.delivery_id(), 'delivered', null, case when zm_test.pin() = '0000' then '1111' else '0000' end, null) ->> 'ok')$q$), 'false', 'wrong PIN is not delivery');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_partner_update(zm_test.delivery_id(), 'delivered', null, zm_test.pin(), null) ->> 'ok')$q$), 'true', 'right PIN delivers');
select zm_test.expect_equal(zm_test.q($q$select (handed_over_at is not null)::text from public.orders where item_title = 'Chair'$q$), 'true', 'order handed over');
select zm_test.act_as_admin();

-- ===== Promotion, campaigns and plans are off, then on =====
insert into public.listing_images (listing_id, storage_path, position)
  select id, 'x/y.jpg', 0 from public.listings where title = 'Chair';
update public.listings set status = 'active', moderation_status = 'approved' where title = 'Chair';
update public.profiles set seller_status = 'active';
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.promotion_request(zm_test.chair_id(), 7)$q$, 'promotion is off');
select zm_test.expect_error($q$select public.ad_campaign_request(null, 'Easter sale', 'Please advertise my shop sale', 7)$q$, 'campaigns are off');
select zm_test.expect_error($q$select public.seller_plan_request('business_plus', 1)$q$, 'plans are off');
select zm_test.expect_equal(zm_test.q($q$select jsonb_array_length(public.seller_plans_list())::text$q$), '0', 'no plans listed while off');
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('ads.campaigns.enabled', true, 'testing');
select public.feature_switch_set('plans.enabled', true, 'testing');
select zm_test.act_as(:'SELLER');
select zm_test.expect_error($q$select public.ad_campaign_request(null, 'x', 'too short', 7)$q$, 'campaign needs a real title and brief');
select zm_test.expect_error($q$select public.ad_campaign_request(null, 'Easter sale', 'Please advertise my shop sale', 9)$q$, 'only 7, 14 or 30 days');
select public.ad_campaign_request(null, 'Easter sale', 'Please advertise my shop sale on your pages', 14);
select zm_test.act_as(:'OTHER');
select zm_test.expect_error($q$select public.ad_campaign_staff_step(zm_test.camp_id(), 'quote', 500, 'ok')$q$, 'only staff quote');
select zm_test.expect_error($q$select public.ad_campaign_accept(zm_test.camp_id(), true)$q$, 'only the owner accepts');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.ad_campaign_staff_step(zm_test.camp_id(), 'activate', null, 'REF-1')$q$, 'cannot activate before accepted');
select public.ad_campaign_staff_step(zm_test.camp_id(), 'quote', 500, 'Two posts and one banner');
select zm_test.act_as(:'SELLER');
select public.ad_campaign_accept(zm_test.camp_id(), true);
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.ad_campaign_staff_step(zm_test.camp_id(), 'activate', null, '')$q$, 'activation needs the payment reference');
select public.ad_campaign_staff_step(zm_test.camp_id(), 'activate', null, 'MTN-998877');
select zm_test.expect_equal(zm_test.q($q$select status || '/' || quote_zmw::text from public.ad_campaigns$q$), 'active/500.00', 'campaign is active');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.ledger_entries where kind = 'campaign' and status = 'collected'$q$), '1', 'campaign income recorded');
select public.ad_campaign_staff_step(zm_test.camp_id(), 'finish', null, null);

select zm_test.act_as(:'TECH', 'aal2');
select public.fee_setting_set('promotion.price_zmw_7_days', 60, 'owner decision');
select public.feature_switch_set('promotion.enabled', true, 'testing');
select zm_test.act_as(:'SELLER');
select public.promotion_request(zm_test.chair_id(), 7);
select zm_test.act_as(:'FIN', 'aal2');
select public.promotion_decide(zm_test.promo_id(), true, 'AIRTEL-555');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.ledger_entries where kind = 'promotion' and amount_zmw = 60$q$), '1', 'promotion income recorded at the new price');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.promoted_listings_now(10)$q$), '1', 'promoted row shows when on');
select zm_test.act_as(:'TECH', 'aal2');
select public.feature_switch_set('promotion.enabled', false, 'testing off');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.promoted_listings_now(10)$q$), '0', 'promoted row hides when switched off');

-- Plans
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.seller_plan_upsert('Bad Code', 'x', 10, '[]', true)$q$, 'bad code refused');
select public.seller_plan_upsert('business_plus', 'Business Plus', 120, '["Badge","Free monthly promotion"]', true);
select zm_test.act_as(:'SELLER');
select zm_test.expect_equal(zm_test.q($q$select jsonb_array_length(public.seller_plans_list())::text$q$), '1', 'active plan listed');
select zm_test.expect_error($q$select public.seller_plan_request('business_plus', 0)$q$, 'months must be 1 to 12');
select public.seller_plan_request('business_plus', 3);
select zm_test.expect_error($q$select public.seller_plan_request('business_plus', 3)$q$, 'one waiting request at a time');
select zm_test.act_as(:'OTHER');
select zm_test.expect_error($q$select public.seller_plan_decide(zm_test.sub_id(), true, 'REF')$q$, 'only finance decides');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error($q$select public.seller_plan_decide(zm_test.sub_id(), true, '')$q$, 'approval needs the payment reference');
select public.seller_plan_decide(zm_test.sub_id(), true, 'MTN-777');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.ledger_entries where kind = 'plan' and amount_zmw = 360$q$), '1', 'plan income recorded: 3 months x K120');

select zm_test.act_as_admin();
select 'Money switches, tracking, campaigns and plans checks passed' as result;
rollback;
