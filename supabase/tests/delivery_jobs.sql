-- Delivery department milestone 4: jobs, claiming, assigning, accept/reject, reassigning, cancelling, isolation, tracking.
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

select zm_test.make_job('00000000-0000-0000-0000-0000000000f2') as j1 \gset
select set_config('zm.j1', :'j1', false);
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'unassigned', 'job starts unassigned');
select zm_test.expect_equal(zm_test.q($q$select company_allocation_zmw::text from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), '30.00', 'company pay copied from the frozen allocation');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_job_available' and user_id = '00000000-0000-0000-0000-0000000000f3'$q$), '1', 'manager in the area is told');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_job_available' and user_id = '00000000-0000-0000-0000-0000000000f4'$q$), '0', 'manager elsewhere is not told');

select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_available('c0000000-0000-0000-0000-0000000000aa'))::text), '1', 'A sees the job');
select zm_test.expect_equal((select (public.delivery_job_available('c0000000-0000-0000-0000-0000000000aa') -> 0 ? 'drop_address')::text), 'false', 'no street address before claiming');
select zm_test.expect_error($$select public.delivery_job_available('c0000000-0000-0000-0000-0000000000bb')$$, 'A looking at B queue');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_available('c0000000-0000-0000-0000-0000000000bb'))::text), '0', 'B sees nothing for another area');
select zm_test.expect_error($$select public.delivery_job_claim(current_setting('zm.j1')::uuid, 'c0000000-0000-0000-0000-0000000000bb')$$, 'B claiming outside its area');
select zm_test.expect_denied($$select * from public.delivery_jobs$$, 'reading jobs directly');
select zm_test.expect_denied($$update public.delivery_jobs set status = 'delivered'$$, 'writing jobs directly');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f9');
select zm_test.expect_error($$select public.delivery_job_claim(current_setting('zm.j1')::uuid, 'c0000000-0000-0000-0000-0000000000aa')$$, 'stranger claiming');

select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select public.delivery_job_claim(current_setting('zm.j1')::uuid, 'c0000000-0000-0000-0000-0000000000aa');
select zm_test.expect_error($$select public.delivery_job_claim(current_setting('zm.j1')::uuid, 'c0000000-0000-0000-0000-0000000000aa')$$, 'claiming twice');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_available('c0000000-0000-0000-0000-0000000000aa'))::text), '0', 'claimed job leaves the queue');
select zm_test.expect_error($$select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000002')$$, 'bicycle for a motorbike job');
select zm_test.expect_error($$select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000003')$$, 'driver from another company');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000003')$$, 'other manager assigning');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000001');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'offered', 'offered to the driver');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_assigned' and user_id = '00000000-0000-0000-0000-0000000000f5'$q$), '1', 'driver notified');
select zm_test.expect_error($$select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000004')$$, 'assigning a job that already has a driver');

select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_driver_list())::text), '1', 'driver sees the offer');
select zm_test.expect_equal((select (public.delivery_job_driver_list() -> 0 ->> 'drop_address')), null, 'no address before accepting');
select zm_test.expect_equal((select (public.delivery_job_driver_list() -> 0 ? 'buyer_phone')::text), 'false', 'no buyer phone number');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f6');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_driver_list())::text), '0', 'another driver sees nothing');
select zm_test.expect_error($$select public.delivery_job_respond(current_setting('zm.j1')::uuid, true)$$, 'another driver accepting');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f7');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_driver_list())::text), '0', 'driver of another company sees nothing');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_job_respond(current_setting('zm.j1')::uuid, false, '')$$, 'rejecting without reason');
select public.delivery_job_respond(current_setting('zm.j1')::uuid, false, 'bike broke down');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'claimed', 'rejection returns job to company');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_rejected' and user_id = '00000000-0000-0000-0000-0000000000f3'$q$), '1', 'manager told of rejection');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_driver_list())::text), '0', 'rejected job gone from driver list');

-- Offer again, accept, then reassign.
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select public.delivery_job_assign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000001');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select public.delivery_job_respond(current_setting('zm.j1')::uuid, true);
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'accepted', 'accepted');
select zm_test.expect_equal(zm_test.q($q$select availability from public.delivery_company_drivers where id = 'd0000000-0000-0000-0000-000000000001'$q$), 'busy', 'accepting makes the driver busy');
select zm_test.expect_equal((select (public.delivery_job_driver_list() -> 0 ->> 'drop_address')), 'Plot 9, Kabulonga', 'address shown after accepting');
select zm_test.expect_equal((select (public.delivery_job_driver_list() -> 0 ->> 'buyer_first_name')), 'Buyer', 'only the first name');
select zm_test.expect_error($$select public.delivery_job_respond(current_setting('zm.j1')::uuid, true)$$, 'accepting twice');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_error($$select public.delivery_job_reassign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000004', '')$$, 'reassigning without a reason');
select zm_test.expect_error($$select public.delivery_job_reassign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000001', 'same driver')$$, 'reassigning to the same driver');
select public.delivery_job_reassign(current_setting('zm.j1')::uuid, 'd0000000-0000-0000-0000-000000000004', 'driver one is unwell');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'offered', 'reassigned job is offered again');
select zm_test.expect_equal(zm_test.q($q$select availability from public.delivery_company_drivers where id = 'd0000000-0000-0000-0000-000000000001'$q$), 'available', 'previous driver freed');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_reassigned' and user_id = '00000000-0000-0000-0000-0000000000f5'$q$), '1', 'previous driver told');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_driver_list())::text), '0', 'previous driver no longer sees the job');
select zm_test.act_as('00000000-0000-0000-0000-0000000000fb');
select public.delivery_job_respond(current_setting('zm.j1')::uuid, true);

-- Tracking: buyer and seller see the progress, not private details; strangers see nothing.
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_equal(zm_test.q($q$select public.delivery_job_track((select order_id from public.delivery_jobs where id = current_setting('zm.j1')::uuid)) ->> 'status'$q$), 'accepted', 'buyer sees status');
select zm_test.expect_equal(zm_test.q($q$select public.delivery_job_track((select order_id from public.delivery_jobs where id = current_setting('zm.j1')::uuid)) ->> 'driver_first_name'$q$), 'Driver', 'buyer sees driver first name');
select zm_test.expect_equal(zm_test.q($q$select (public.delivery_job_track((select order_id from public.delivery_jobs where id = current_setting('zm.j1')::uuid)) ? 'driver_phone')::text$q$), 'false', 'buyer does not see a phone');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f9');
select zm_test.expect_error($$select public.delivery_job_track((select order_id from public.delivery_jobs where id = current_setting('zm.j1')::uuid))$$, 'stranger tracking');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select public.delivery_job_set_pickup_note(current_setting('zm.j1')::uuid, 'Ask for Sam at the gate');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_error($$select public.delivery_job_set_pickup_note(current_setting('zm.j1')::uuid, 'buyer editing pickup')$$, 'buyer editing the pickup note');

-- Cancelling: the right manager (or the delivery admin), with a reason, and only before collection.
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_job_cancel(current_setting('zm.j1')::uuid, 'not my job but cancel')$$, 'other company cancelling');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_error($$select public.delivery_job_cancel(current_setting('zm.j1')::uuid, '')$$, 'cancel without reason');
select zm_test.act_as_admin();
update public.delivery_jobs set status = 'collected' where id = current_setting('zm.j1')::uuid;
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_error($$select public.delivery_job_cancel(current_setting('zm.j1')::uuid, 'too late to cancel')$$, 'cancel after collection');
select zm_test.act_as_admin();
update public.delivery_jobs set status = 'accepted' where id = current_setting('zm.j1')::uuid;
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select public.delivery_job_cancel(current_setting('zm.j1')::uuid, 'seller withdrew the item');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j1')::uuid$q$), 'cancelled', 'cancelled');
select zm_test.expect_equal(zm_test.q($q$select availability from public.delivery_company_drivers where id = 'd0000000-0000-0000-0000-000000000004'$q$), 'available', 'driver freed by cancellation');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_cancelled' and user_id = '00000000-0000-0000-0000-0000000000f2'$q$), '1', 'buyer told of cancellation');

-- Every step is on record, attributable, and cannot be edited.
select zm_test.expect_equal(zm_test.q($q$select string_agg(event, ' | ' order by id) from public.delivery_job_events where job_id = current_setting('zm.j1')::uuid$q$),
  'job created | company took the job | driver offered the job | driver rejected | driver offered the job | driver accepted | reassigned | driver accepted | job cancelled', 'full event history');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.delivery_job_events where job_id = current_setting('zm.j1')::uuid and actor_id is null$q$), '0', 'every event has an actor');
select zm_test.expect_error($$update public.delivery_job_events set note = 'edited'$$, 'editing history');
select zm_test.expect_error($$delete from public.delivery_job_events$$, 'deleting history');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_events_list(current_setting('zm.j1')::uuid))::text), '9', 'manager can read the history');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_job_events_list(current_setting('zm.j1')::uuid)$$, 'other company reading history');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_company_list('c0000000-0000-0000-0000-0000000000bb'))::text), '0', 'B company list is empty');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_company_list('c0000000-0000-0000-0000-0000000000aa', 'cancelled'))::text), '1', 'A company list filter by status');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_job_company_list('c0000000-0000-0000-0000-0000000000aa', 'delivered'))::text), '0', 'A company list filter excludes others');

-- Automatic accept when the setting says so; delivery admin may cancel too.
select zm_test.act_as_admin();
update public.platform_settings set value = '0' where key = 'delivery.assignment.require_accept';
select zm_test.make_job('00000000-0000-0000-0000-0000000000f9') as j2 \gset
select set_config('zm.j2', :'j2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select public.delivery_job_claim(current_setting('zm.j2')::uuid, 'c0000000-0000-0000-0000-0000000000aa');
select public.delivery_job_assign(current_setting('zm.j2')::uuid, 'd0000000-0000-0000-0000-000000000001');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j2')::uuid$q$), 'accepted', 'automatic accept when configured');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f8', 'aal2');
select public.delivery_job_cancel(current_setting('zm.j2')::uuid, 'safety check by delivery administrator');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j2')::uuid$q$), 'cancelled', 'delivery admin cancelled');

-- No job without the engine (company pay unknown) or with the department switched off.
select zm_test.act_as_admin();
update public.platform_settings set value = '0' where key = 'delivery.pricing.enabled';
select zm_test.new_listing(false) as l9 \gset
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment, delivery_address, delivery_location_id)
  values (:'l9'::uuid, '00000000-0000-0000-0000-0000000000fb', '00000000-0000-0000-0000-0000000000f1', 'Buyer', 'Seller Sam', 'Job item', 110, 'requested', 'delivery', 'Plot 1', :loc1::int);
select id::text as o3 from public.orders where buyer_id = '00000000-0000-0000-0000-0000000000fb' \gset
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select public.confirm_order(:'o3'::uuid, 5);
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.delivery_jobs where order_id = :'o3'::uuid), '0', 'no job when the engine is off');
do $$ begin raise notice 'PASS: delivery jobs m4'; end $$;
rollback;
