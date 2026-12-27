-- Delivery department milestone 5: secure collection and delivery codes, proof photos, lockout, no bypass.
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
declare jid uuid := zm_test.make_job('00000000-0000-0000-0000-0000000000f2');
begin
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
  perform public.delivery_job_claim(jid, 'c0000000-0000-0000-0000-0000000000aa');
  perform public.delivery_job_assign(jid, 'd0000000-0000-0000-0000-000000000001');
  perform zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
  perform public.delivery_job_respond(jid, true);
  perform zm_test.act_as_admin();
  return jid;
end $$;
grant execute on all functions in schema zm_test to authenticated;

select zm_test.accepted_job() as j \gset
select set_config('zm.j', :'j', false);
select set_config('zm.s', '00000000-0000-0000-0000-0000000000f1', false);

-- who may show which code
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_error($$select public.delivery_code_issue(current_setting('zm.j')::uuid, 'collection')$$, 'buyer showing the collection code');
select zm_test.expect_error($$select public.delivery_code_issue(current_setting('zm.j')::uuid, 'delivery')$$, 'delivery code before transit');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f9');
select zm_test.expect_error($$select public.delivery_code_issue(current_setting('zm.j')::uuid, 'collection')$$, 'stranger');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_code_issue(current_setting('zm.j')::uuid, 'collection')$$, 'driver making their own code');
select zm_test.expect_denied($$select * from public.delivery_codes$$, 'reading codes directly');
select zm_test.expect_denied($$update public.delivery_jobs set status = 'collected'$$, 'driver setting collected directly');
select zm_test.expect_denied($$select public.delivery_hash('a','b')$$, 'hash helper is internal');

-- seller issues a code; only hashes are stored
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select public.delivery_code_issue(current_setting('zm.j')::uuid, 'collection') as c1 \gset
select set_config('zm.pin1', :'c1'::jsonb ->> 'pin', false), set_config('zm.qr1', :'c1'::jsonb ->> 'qr', false);
select zm_test.expect_equal(length(current_setting('zm.pin1'))::text, '6', 'pin is 6 digits');
select zm_test.expect_equal((current_setting('zm.pin1') ~ '^[0-9]{6}$')::text, 'true', 'pin is digits');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.delivery_codes where pin_hash = current_setting('zm.pin1') or qr_hash = current_setting('zm.qr1')$q$), '0', 'plain codes are not stored');

-- a second code replaces the first
select public.delivery_code_issue(current_setting('zm.j')::uuid, 'collection') as c2 \gset
select set_config('zm.pin2', :'c2'::jsonb ->> 'pin', false), set_config('zm.qr2', :'c2'::jsonb ->> 'qr', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_equal((public.delivery_collect_verify(current_setting('zm.j')::uuid, current_setting('zm.pin1')) ->> 'ok'), 'false', 'old code replaced');

-- another driver cannot verify
select zm_test.act_as('00000000-0000-0000-0000-0000000000f6');
select zm_test.expect_error($$select public.delivery_collect_verify(current_setting('zm.j')::uuid, current_setting('zm.pin2'))$$, 'other driver verifying');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
-- cannot skip: transit before collection, proof before delivery
select zm_test.expect_error($$select public.delivery_start_transit(current_setting('zm.j')::uuid)$$, 'transit before collection');
select zm_test.expect_error($$select public.delivery_complete_verify(current_setting('zm.j')::uuid, current_setting('zm.pin2'))$$, 'delivering before collection');

-- wrong tries count, then right code works (via QR), then cannot be reused
select zm_test.expect_equal((public.delivery_collect_verify(current_setting('zm.j')::uuid, '000000x') ->> 'tries_left'), '3', 'tries left after 2 wrong');
select zm_test.expect_equal((public.delivery_collect_verify(current_setting('zm.j')::uuid, null, 'nope') ->> 'ok'), 'false', 'wrong qr');
select zm_test.expect_equal((public.delivery_collect_verify(current_setting('zm.j')::uuid, null, current_setting('zm.qr2')) ->> 'ok'), 'true', 'right QR collects');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j')::uuid$q$), 'collected', 'job collected');
select zm_test.expect_error($$select public.delivery_collect_verify(current_setting('zm.j')::uuid, current_setting('zm.pin2'))$$, 'reusing a used code');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.delivery_verify_log where job_id = current_setting('zm.j')::uuid and not ok$q$), '3', 'failures are logged');

-- transit, then buyer code
select zm_test.expect_error($$select public.delivery_complete_verify(current_setting('zm.j')::uuid, '123456')$$, 'delivering before transit');
select public.delivery_start_transit(current_setting('zm.j')::uuid);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select zm_test.expect_error($$select public.delivery_code_issue(current_setting('zm.j')::uuid, 'delivery')$$, 'seller showing the buyer code');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select public.delivery_code_issue(current_setting('zm.j')::uuid, 'delivery') as d1 \gset
select set_config('zm.dpin', :'d1'::jsonb ->> 'pin', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_complete_verify(current_setting('zm.j')::uuid, current_setting('zm.dpin'))$$, 'delivery without a photo');
select zm_test.expect_error($$select public.delivery_proof_add(current_setting('zm.j')::uuid, 'delivery', 'elsewhere/x.jpg')$$, 'photo outside the job folder');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f6');
select zm_test.expect_error($$select public.delivery_proof_add(current_setting('zm.j')::uuid, 'delivery', current_setting('zm.j') || '/a.jpg')$$, 'other driver adding a photo');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select public.delivery_proof_add(current_setting('zm.j')::uuid, 'delivery', current_setting('zm.j') || '/a.jpg', -15.4, 28.3);
select zm_test.expect_equal(zm_test.q($q$select coalesce(latitude::text,'none') from public.delivery_proofs where job_id = current_setting('zm.j')::uuid$q$), 'none', 'GPS thrown away by default');
select zm_test.expect_denied($$update public.delivery_proofs set kind = 'pickup'$$, 'editing proofs');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_proof_list(current_setting('zm.j')::uuid))::text), '1', 'buyer sees the photo');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f9');
select zm_test.expect_error($$select public.delivery_proof_list(current_setting('zm.j')::uuid)$$, 'stranger listing photos');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_proof_list(current_setting('zm.j')::uuid)$$, 'other company manager listing photos');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');

-- lockout: five wrong tries lock the code, even the right one then fails
select zm_test.expect_equal((public.delivery_complete_verify(current_setting('zm.j')::uuid, '1') ->> 'ok'), 'false', 'wrong 1');
select public.delivery_complete_verify(current_setting('zm.j')::uuid, '2');
select public.delivery_complete_verify(current_setting('zm.j')::uuid, '3');
select public.delivery_complete_verify(current_setting('zm.j')::uuid, '4');
select public.delivery_complete_verify(current_setting('zm.j')::uuid, '5');
select zm_test.expect_equal((public.delivery_complete_verify(current_setting('zm.j')::uuid, current_setting('zm.dpin')) ->> 'ok'), 'false', 'locked code refuses the right PIN');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_code_locked' and user_id = '00000000-0000-0000-0000-0000000000f2'$q$), '1', 'buyer told of lock');
select zm_test.expect_equal(zm_test.q($q$select count(*)::text from public.notifications where type = 'delivery_code_locked' and user_id = '00000000-0000-0000-0000-0000000000f3'$q$), '1', 'manager told of lock');

-- a new code unlocks the path; delivery completes, order updated, driver freed
select zm_test.act_as('00000000-0000-0000-0000-0000000000f2');
select public.delivery_code_issue(current_setting('zm.j')::uuid, 'delivery') as d2 \gset
select set_config('zm.dpin2', :'d2'::jsonb ->> 'pin', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_equal((public.delivery_complete_verify(current_setting('zm.j')::uuid, current_setting('zm.dpin2')) ->> 'ok'), 'true', 'new code delivers');
select zm_test.expect_equal(zm_test.q($q$select status from public.delivery_jobs where id = current_setting('zm.j')::uuid$q$), 'delivered', 'job delivered');
select zm_test.expect_equal(zm_test.q($q$select (o.handed_over_at is not null)::text from public.orders o join public.delivery_jobs j on j.order_id = o.id where j.id = current_setting('zm.j')::uuid$q$), 'true', 'order marked handed over');
select zm_test.expect_equal(zm_test.q($q$select availability from public.delivery_company_drivers where id = 'd0000000-0000-0000-0000-000000000001'$q$), 'available', 'driver free again');
select zm_test.expect_error($$select public.delivery_complete_verify(current_setting('zm.j')::uuid, current_setting('zm.dpin2'))$$, 'second delivery with same code');

-- expiry
select zm_test.act_as_admin();
select zm_test.accepted_job() as j2 \gset
select set_config('zm.j2', :'j2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000f1');
select public.delivery_code_issue(current_setting('zm.j2')::uuid, 'collection') as e1 \gset
select set_config('zm.epin', :'e1'::jsonb ->> 'pin', false);
select zm_test.act_as_admin();
update public.delivery_codes set expires_at = now() - interval '1 minute' where job_id = current_setting('zm.j2')::uuid;
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_equal((public.delivery_collect_verify(current_setting('zm.j2')::uuid, current_setting('zm.epin')) ->> 'ok'), 'false', 'expired code refused');

-- failure log visible to the right people only
select zm_test.act_as('00000000-0000-0000-0000-0000000000f3');
select zm_test.expect_equal((select (jsonb_array_length(public.delivery_verify_log_list(current_setting('zm.j')::uuid)) >= 8)::text), 'true', 'manager sees log');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f4');
select zm_test.expect_error($$select public.delivery_verify_log_list(current_setting('zm.j')::uuid)$$, 'other manager seeing log');
select zm_test.act_as('00000000-0000-0000-0000-0000000000f5');
select zm_test.expect_error($$select public.delivery_verify_log_list(current_setting('zm.j')::uuid)$$, 'driver seeing log');

do $$ begin raise notice 'PASS: delivery verification'; end $$;
rollback;
