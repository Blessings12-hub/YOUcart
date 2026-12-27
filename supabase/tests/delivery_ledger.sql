-- Delivery department milestone 6: failed attempts, incidents and disputes, the ledger, reversals and settlements.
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
  ('00000000-0000-0000-0000-0000000000f1', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-0000000000f2', 'buyer@example.test', '{"display_name":"Buyer Bo Mwale"}', now()),
  ('00000000-0000-0000-0000-0000000000f3', 'mgrA@example.test', '{"display_name":"Manager A"}', now()),
  ('00000000-0000-0000-0000-0000000000f4', 'mgrB@example.test', '{"display_name":"Manager B"}', now()),
  ('00000000-0000-0000-0000-0000000000f5', 'drv1@example.test', '{"display_name":"Driver One"}', now()),
  ('00000000-0000-0000-0000-0000000000f6', 'drv2@example.test', '{"display_name":"Driver Two"}', now()),
  ('00000000-0000-0000-0000-0000000000f7', 'drv3@example.test', '{"display_name":"Driver Three"}', now()),
  ('00000000-0000-0000-0000-0000000000f8', 'dadmin@example.test', '{"display_name":"Delivery Admin"}', now()),
  ('00000000-0000-0000-0000-0000000000f9', 'stranger@example.test', '{"display_name":"Stranger"}', now()),
  ('00000000-0000-0000-0000-0000000000fb', 'drv4@example.test', '{"display_name":"Driver Four"}', now());
insert into public.delivery_admins (user_id) values ('00000000-0000-0000-0000-0000000000f8');
update public.platform_settings set value = '1' where key in ('delivery.department.enabled', 'delivery.pricing.enabled');
update public.platform_settings set value = '1000' where key like 'rate_limit.%.max';
update public.platform_settings set value = '10' where key = 'fees.commission.percent';
select id::text as loc1 from public.locations order by id limit 1 \gset
select id::text as loc2 from public.locations order by id offset 1 limit 1 \gset
select id::text as catid from public.categories where slug = 'electronics' \gset

insert into public.delivery_zones (id, name) values ('a0000000-0000-0000-0000-000000000001', 'Zone One');
insert into public.delivery_zone_locations (location_id, zone_id) values (:loc1::int, 'a0000000-0000-0000-0000-000000000001');
insert into public.delivery_rates (zone_id, vehicle_type, rate_zmw) values ('a0000000-0000-0000-0000-000000000001', 'motorbike', 30);
insert into public.delivery_companies (id, name, phone, status, created_by) values
  ('c0000000-0000-0000-0000-0000000000aa', 'Company A', '0971000011', 'approved', '00000000-0000-0000-0000-0000000000f3'),
  ('c0000000-0000-0000-0000-0000000000bb', 'Company B', '0971000022', 'approved', '00000000-0000-0000-0000-0000000000f4');
insert into public.delivery_company_members (company_id, user_id) values
  ('c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000f3'), ('c0000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-0000000000f4');
insert into public.delivery_company_areas values ('c0000000-0000-0000-0000-0000000000aa', :loc1::int), ('c0000000-0000-0000-0000-0000000000bb', :loc2::int);
insert into public.delivery_company_vehicles values ('c0000000-0000-0000-0000-0000000000aa', 'motorbike'), ('c0000000-0000-0000-0000-0000000000aa', 'bicycle'), ('c0000000-0000-0000-0000-0000000000bb', 'motorbike');
insert into public.delivery_driver_invites (company_id, user_id) values
  ('c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000f5'),
  ('c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000f6'),
  ('c0000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-0000000000f7'),
  ('c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000fb');
insert into public.delivery_company_drivers (id, company_id, user_id, full_name, phone, vehicle_type, status, availability) values
  ('d0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000f5', 'Driver One', '0972000001', 'motorbike', 'approved', 'available'),
  ('d0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000f6', 'Driver Two', '0972000002', 'bicycle', 'approved', 'available'),
  ('d0000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-0000000000f7', 'Driver Three', '0972000003', 'motorbike', 'approved', 'available'),
  ('d0000000-0000-0000-0000-000000000004', 'c0000000-0000-0000-0000-0000000000aa', '00000000-0000-0000-0000-0000000000fb', 'Driver Four', '0972000004', 'motorbike', 'approved', 'available');
insert into public.delivery_driver_areas values ('d0000000-0000-0000-0000-000000000001', :loc1::int), ('d0000000-0000-0000-0000-000000000002', :loc1::int),
  ('d0000000-0000-0000-0000-000000000003', :loc2::int), ('d0000000-0000-0000-0000-000000000004', :loc1::int);

create function zm_test.q(p_sql text) returns text language plpgsql security definer as $$
declare r text; begin execute p_sql into r; return r; end $$;
grant execute on function zm_test.q(text) to authenticated;
create function zm_test.new_listing(p_priced boolean) returns uuid language plpgsql as $$
declare l uuid := gen_random_uuid();
begin
  insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
    select l, '00000000-0000-0000-0000-0000000000f1', (select id from public.categories where slug = 'electronics'), (select id from public.locations order by id limit 1),
           'Job item', 'An item to deliver today', 100, 'used_good', 'draft', 'approved';
  insert into public.listing_images (listing_id, storage_path, position) values (l, 'x/' || l || '.jpg', 0);
  update public.listings set status = 'active' where id = l;
  if p_priced then
    perform zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
    perform public.listing_pricing_set(l, 100, 'free_inclusive', 'motorbike');
    perform zm_test.act_as_admin();
  end if;
  update public.listings set moderation_status = 'approved', status = 'active' where id = l;
  return l;
end $$;
create function zm_test.make_job(p_buyer uuid) returns uuid language plpgsql as $$
declare oid uuid; jid uuid; l uuid := zm_test.new_listing(true);
begin
  insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
    values (l, p_buyer, '00000000-0000-0000-0000-0000000000f1', 'Buyer', 'Seller Sam', 'Job item', 110, 'requested', 'delivery', 'Plot 9, Kabulonga', (select id from public.locations order by id limit 1))
    returning id into oid;
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
  perform public.confirm_order(oid, 0);
  perform zm_test.act_as_admin();
  select id into jid from public.delivery_jobs where order_id = oid;
  return jid;
end $$;
grant execute on all functions in schema zm_test to authenticated;


create function zm_test.accepted_job() returns uuid language plpgsql as $$
declare jid uuid;
begin
  perform zm_test.act_as_admin();
  jid := zm_test.make_job('00000000-0000-0000-0000-0000000000f2');
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
  perform public.delivery_job_claim(jid, 'c0000000-0000-0000-0000-0000000000aa');
  perform public.delivery_job_assign(jid, 'd0000000-0000-0000-0000-000000000001');
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
  perform public.delivery_job_respond(jid, true);
  perform zm_test.act_as_admin();
  return jid;
end $$;
-- takes a job as far as in_transit (p_deliver true: all the way to delivered)
create function zm_test.run_job(p_deliver boolean) returns uuid language plpgsql as $$
declare jid uuid := zm_test.accepted_job(); c jsonb;
begin
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
  c := public.delivery_code_issue(jid, 'collection');
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
  perform public.delivery_collect_verify(jid, c ->> 'pin');
  perform public.delivery_start_transit(jid);
  if p_deliver then
    perform public.delivery_proof_add(jid, 'delivery', jid || '/p.jpg');
    perform zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
    c := public.delivery_code_issue(jid, 'delivery');
    perform zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
    perform public.delivery_complete_verify(jid, c ->> 'pin');
  end if;
  perform zm_test.act_as_admin();
  return jid;
end $$;
grant execute on all functions in schema zm_test to authenticated;

-- 1. failure before collection: job goes back to the company
select zm_test.accepted_job() as a1 \gset
select set_config('zm.a1', :'a1', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f6');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.a1')::uuid, 'seller_unavailable')$$, 'other driver failing the job');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.a1')::uuid, 'buyer_unavailable')$$, 'buyer unavailable before collection');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.a1')::uuid, 'made_up')$$, 'unknown reason');
select zm_test.expect_equal((public.delivery_job_fail(current_setting('zm.a1')::uuid, 'seller_unavailable', 'shop closed') ->> 'result'), 'returned_to_company', 'pickup failed');
select zm_test.expect_equal(zm_test.q($q$select status || ':' || coalesce(driver_id::text,'none') || ':' || attempts from public.delivery_jobs where id = current_setting('zm.a1')::uuid$q$), 'claimed:none:1', 'back with the company');
select zm_test.expect_equal(zm_test.q($q$select availability from public.delivery_company_drivers where id = 'd0000000-0000-0000-0000-000000000001'$q$), 'available', 'driver freed');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.delivery_incidents where job_id = current_setting('zm.a1')::uuid and status = 'open'$q$), '1', 'incident opened');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_incident' and user_id = '00000000-0000-0000-0000-0000000000f3'$q$), '1', 'manager told');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_incident' and user_id = '00000000-0000-0000-0000-0000000000f8'$q$), '1', 'delivery admin told');

-- 2. failure after collection: retry, then failed; damaged needs a photo
select zm_test.run_job(false) as t1 \gset
select set_config('zm.t1', :'t1', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.t1')::uuid, 'seller_unavailable')$$, 'seller unavailable after collection');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.t1')::uuid, 'item_damaged')$$, 'damage without a photo');
select zm_test.expect_equal((public.delivery_job_fail(current_setting('zm.t1')::uuid, 'buyer_unavailable') ->> 'result'), 'will_retry', 'first miss retries');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.t1')::uuid$q$), 'in_transit', 'still in transit');
select zm_test.expect_equal((public.delivery_job_fail(current_setting('zm.t1')::uuid, 'wrong_address') ->> 'result'), 'failed', 'second miss fails the job');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.allocation_ledger where job_id = current_setting('zm.t1')::uuid$q$), '0', 'no earnings for a failed job');
select zm_test.expect_error($$select public.delivery_job_fail(current_setting('zm.t1')::uuid, 'other')$$, 'failing twice');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_job_requeue(current_setting('zm.t1')::uuid, 'again')$$, 'other company requeueing');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_error($$select public.delivery_job_requeue(current_setting('zm.a1')::uuid, 'again')$$, 'requeue a job that is not failed');
select public.delivery_job_requeue(current_setting('zm.t1')::uuid, 'buyer now at home') as nj \gset
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = '$q$ || :'nj' || $q$'$q$), 'unassigned', 'new job queued');

select zm_test.run_job(false) as t2 \gset
select set_config('zm.t2', :'t2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select public.delivery_proof_add(current_setting('zm.t2')::uuid, 'damage', current_setting('zm.t2') || '/d.jpg');
select zm_test.expect_equal((public.delivery_job_fail(current_setting('zm.t2')::uuid, 'item_damaged', 'box crushed') ->> 'result'), 'failed', 'damage fails at once');

-- 3. ledger on delivery
select zm_test.run_job(true) as da \gset
select set_config('zm.da', :'da', false);
select zm_test.expect_equal(zm_test.q($q$select string_agg(kind || '=' || amount_zmw, ',' order by kind) from public.allocation_ledger where job_id = current_setting('zm.da')::uuid$q$),
  'commission=10.00,delivery_company=30.00,seller_share=100.00', 'three shares posted from the frozen allocation');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.allocation_ledger where job_id = current_setting('zm.da')::uuid and snapshot is not null$q$), '3', 'rate snapshot kept');
select zm_test.expect_denied($$update public.allocation_ledger set amount_zmw = 1$$, 'driver editing ledger');
select zm_test.act_as_admin();
select zm_test.expect_error($$update public.allocation_ledger set amount_zmw = 1$$, 'even the owner cannot edit the ledger');
select zm_test.expect_error($$delete from public.allocation_ledger$$, 'nobody can delete ledger rows');
select zm_test.expect_error($$insert into public.allocation_ledger (order_id, job_id, kind, party, amount_zmw) select order_id, id, 'commission', 'youcart', 10 from public.delivery_jobs where id = current_setting('zm.da')::uuid$$, 'posting twice');

-- seller sees only their own line
select set_config('zm.oa', (select order_id::text from public.delivery_jobs where id = :'da'::uuid), false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_ledger_for_order(current_setting('zm.oa')::uuid))::text), '1', 'seller sees one line');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_error($$select public.delivery_ledger_for_order(current_setting('zm.oa')::uuid)$$, 'buyer reading the ledger');

-- 4. disputes
select zm_test.act_as('00000000-0000-0000-0000-0000000000f9');
select zm_test.expect_error($$select public.delivery_incident_report(current_setting('zm.da')::uuid, 'not_received', 'x')$$, 'stranger reporting');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_error($$select public.delivery_incident_report(current_setting('zm.da')::uuid, 'not_received', '')$$, 'report without words');
select public.delivery_incident_report(current_setting('zm.da')::uuid, 'not_received', 'Nothing came') as inc \gset
select set_config('zm.inc', :'inc', false);
select zm_test.expect_equal((select jsonb_array_length(public.delivery_incident_mine(current_setting('zm.da')::uuid))::text), '1', 'buyer sees own report');
select zm_test.expect_error($$select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'upheld', 'none', 'ok')$$, 'buyer resolving own dispute');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'upheld', 'none', 'ok')$$, 'other company resolving');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_incident_list('c0000000-0000-0000-0000-0000000000bb'))::text), '0', 'other company sees none of it');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_incident_list('c0000000-0000-0000-0000-0000000000aa'))::text), '5', 'company sees its open reports');
select zm_test.expect_error($$select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'upheld', 'company', 'refund')$$, 'manager reversing earnings');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select zm_test.expect_error($$select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'rejected', 'company', 'x')$$, 'reversal on a rejected report');
select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'upheld', 'company', 'Driver did not hand over; company pay taken back');
select zm_test.expect_equal(zm_test.q($q$select amount_zmw::text from public.allocation_ledger where job_id = current_setting('zm.da')::uuid and kind = 'reversal'$q$), '-30.00', 'company pay reversed');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.allocation_ledger where job_id = current_setting('zm.da')::uuid$q$), '4', 'originals kept, one new row');
select zm_test.expect_error($$select public.delivery_incident_resolve(current_setting('zm.inc')::uuid, 'upheld', 'company', 'again')$$, 'resolving twice');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_incident_resolved' and user_id = '00000000-0000-0000-0000-0000000000f2'$q$), '1', 'buyer told the result');

-- 5. settlements
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select zm_test.expect_error($$select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa')$$, 'settlement while switch is off');
select zm_test.act_as_admin();
update public.platform_settings set value = '1' where key = 'delivery.settlement.enabled';
update public.platform_settings set value = '0' where key = 'delivery.dispute_window_hours';
select zm_test.run_job(true) as db \gset
select set_config('zm.db', :'db', false);
select zm_test.run_job(true) as dc \gset
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal(public.delivery_company_earnings('c0000000-0000-0000-0000-0000000000aa') ->> 'net_zmw', '60.00', 'net earnings: 90 earned, 30 reversed');
select zm_test.expect_error($$select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa')$$, 'manager creating a settlement');
select zm_test.expect_error($$select public.delivery_company_earnings('c0000000-0000-0000-0000-0000000000bb')$$, 'earnings of another company');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select zm_test.expect_error($$select public.delivery_settlement_mark_paid(gen_random_uuid(), 'x')$$, 'paying a settlement that does not exist');
select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa') as st \gset
select set_config('zm.st', :'st', false);
select zm_test.expect_equal(zm_test.q($q$select total_zmw::text from public.delivery_settlements where id = current_setting('zm.st')::uuid$q$), '60.00', 'settlement = B + C (A was reversed)');
select zm_test.expect_error($$select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa')$$, 'second settlement with nothing new');
select zm_test.expect_error($$select public.delivery_settlement_mark_paid(current_setting('zm.st')::uuid, '')$$, 'paid without reference');
select public.delivery_settlement_mark_paid(current_setting('zm.st')::uuid, 'BANK-REF-1');
select zm_test.expect_error($$select public.delivery_settlement_mark_paid(current_setting('zm.st')::uuid, 'BANK-REF-2')$$, 'marking paid twice');
select zm_test.expect_error($$insert into public.delivery_settlement_items values ((select min(ledger_id) from public.delivery_settlement_items), gen_random_uuid())$$, 'same ledger row in two settlements');

-- a later refund of money already paid is taken off the next settlement
select zm_test.act_as_admin();
update public.platform_settings set value = '48' where key = 'delivery.dispute_window_hours';
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select public.delivery_incident_report(current_setting('zm.db')::uuid, 'item_damaged', 'Item was broken') as inc2 \gset
select set_config('zm.inc2', :'inc2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select public.delivery_incident_resolve(current_setting('zm.inc2')::uuid, 'upheld', 'company', 'Damaged in transit');
select zm_test.act_as_admin();
update public.platform_settings set value = '0' where key = 'delivery.dispute_window_hours';
select zm_test.run_job(true) as dd \gset
select zm_test.run_job(true) as de \gset
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa') as st2 \gset
select zm_test.expect_equal(zm_test.q($q$select total_zmw::text from public.delivery_settlements where id = '$q$ || :'st2' || $q$'$q$), '30.00', 'second settlement: two new jobs (60) minus the refund (30)');
select zm_test.expect_error($$select public.delivery_settlement_create('c0000000-0000-0000-0000-0000000000aa')$$, 'nothing left to settle');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal(public.delivery_company_earnings('c0000000-0000-0000-0000-0000000000aa') ->> 'outstanding_zmw', '30.00', 'outstanding = unpaid second settlement');

do $$ begin raise notice 'PASS: delivery failures and ledger'; end $$;
rollback;
