-- Delivery department milestone 2: driver registration, approval, suspension, document access, company isolation.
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
  ('00000000-0000-0000-0000-0000000000a1', 'mgrA@example.test', '{"display_name":"Manager A"}', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'mgrB@example.test', '{"display_name":"Manager B"}', now()),
  ('00000000-0000-0000-0000-0000000000a3', 'drv1@example.test', '{"display_name":"Driver One"}', now()),
  ('00000000-0000-0000-0000-0000000000a4', 'drv2@example.test', '{"display_name":"Driver Two"}', now()),
  ('00000000-0000-0000-0000-0000000000a5', 'dadmin@example.test', '{"display_name":"Delivery Admin"}', now()),
  ('00000000-0000-0000-0000-0000000000a6', 'rando@example.test', '{"display_name":"Random"}', now());
update public.platform_settings set value = '1' where key = 'delivery.department.enabled';
insert into public.delivery_admins (user_id) values ('00000000-0000-0000-0000-0000000000a5');
insert into public.delivery_companies (id, name, phone, status, created_by) values
  ('c0000000-0000-0000-0000-00000000000a', 'Company A', '0971000011', 'approved', '00000000-0000-0000-0000-0000000000a1'),
  ('c0000000-0000-0000-0000-00000000000b', 'Company B', '0971000022', 'approved', '00000000-0000-0000-0000-0000000000a2'),
  ('c0000000-0000-0000-0000-00000000000c', 'Company C', '0971000033', 'pending', '00000000-0000-0000-0000-0000000000a2');
insert into public.delivery_company_members (company_id, user_id) values
  ('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1'),
  ('c0000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000a2');
select min(id)::text as loc from public.locations \gset

-- Company areas and vehicles: only that company's manager.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select public.delivery_company_set_areas('c0000000-0000-0000-0000-00000000000a', array[:loc::int]);
select public.delivery_company_set_vehicles('c0000000-0000-0000-0000-00000000000a', array['motorbike','bicycle']);
select zm_test.expect_error($$select public.delivery_company_set_vehicles('c0000000-0000-0000-0000-00000000000a', array['rocket'])$$, 'unknown vehicle');
select zm_test.expect_error($$select public.delivery_company_set_areas('c0000000-0000-0000-0000-00000000000b', array[1])$$, 'other company areas');

-- Invitations: only the company's own manager (with two-step sign-in) can invite; nobody signs up without one.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a6');
select zm_test.expect_error($$select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a3')$$, 'stranger inviting');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Random','0972000009',null,'bicycle',null,'nrc','123456/10/1',null,null,'Mum','0973000009','00000000-0000-0000-0000-0000000000a6/photo.jpg','00000000-0000-0000-0000-0000000000a6/id.jpg',null,null,array[1])$$, 'signing up without an invitation');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2');
select zm_test.expect_error($$select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a3')$$, 'manager B inviting for company A');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1', 'aal1');
select zm_test.expect_error($$select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a3')$$, 'manager without two-step sign in inviting');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_error($$select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a1')$$, 'inviting yourself');
select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a3') as inv1 \gset
select set_config('zm.inv1', :'inv1', false);
select zm_test.expect_error($$select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a3')$$, 'inviting twice');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_driver_invite_list('c0000000-0000-0000-0000-00000000000a'))::text), '1', 'manager sees the invitation');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_driver_invites_mine())::text), '1', 'invited person sees the invitation');
select zm_test.expect_equal((select public.delivery_my_access() ->> 'invites'), '1', 'menu counts the invitation');
select zm_test.expect_error($$select public.delivery_driver_invite_cancel(current_setting('zm.inv1')::uuid)$$, 'invited person cancelling');

-- Registration rules.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000c','Driver One','0972000001',null,'bicycle',null,'nrc','123456/10/1',null,null,'Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'pending company');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'motorbike',null,'nrc','123456/10/1',null,null,'Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'motorbike without licence');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'motorbike','BAA 1234','nrc','123456/10/1','L123','2020-01-01','Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'expired licence');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'bicycle',null,'nrc','123456/10/1',null,null,'Mum','0973000001','00000000-0000-0000-0000-0000000000a4/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'photo in someone else folder');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'bicycle',null,'nrc','123456/10/1',null,null,'Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,'{}')$$, 'no area');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'bicycle',null,'nrc','123456/10/1',null,null,'','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'no emergency contact');
select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver One','0972000001',null,'motorbike','BAA 1234','nrc','123456/10/1','L123','2099-01-01','Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,'00000000-0000-0000-0000-0000000000a3/lic.jpg',array[:loc::int]) as d1 \gset
select set_config('zm.d1', :'d1', false);
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000b','Driver One','0972000001',null,'bicycle',null,'nrc','123456/10/1',null,null,'Mum','0973000001','00000000-0000-0000-0000-0000000000a3/photo.jpg','00000000-0000-0000-0000-0000000000a3/id.jpg',null,null,array[1])$$, 'second application');
select zm_test.expect_equal((select public.delivery_driver_mine() ->> 'status'), 'pending', 'driver sees pending');
select zm_test.expect_equal((select (public.delivery_driver_mine() ? 'identity_number')::text), 'false', 'driver record has no identity number');
select zm_test.expect_error($$select public.delivery_driver_set_availability('available')$$, 'pending driver going available');
select zm_test.expect_denied($$select * from public.delivery_company_drivers$$, 'driver reading driver table');
select zm_test.expect_denied($$select * from public.delivery_driver_private$$, 'driver reading private table');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'approve', null)$$, 'driver approving self');
select zm_test.expect_error($$select public.delivery_driver_list('c0000000-0000-0000-0000-00000000000a')$$, 'driver listing drivers');

-- Isolation: manager B and a stranger cannot see or decide anything about company A drivers.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2');
select zm_test.expect_error($$select public.delivery_driver_list('c0000000-0000-0000-0000-00000000000a')$$, 'manager B listing A drivers');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'approve', null)$$, 'manager B approving A driver');
select zm_test.expect_error($$select public.delivery_driver_private_view(current_setting('zm.d1')::uuid)$$, 'manager B reading private details');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_driver_list('c0000000-0000-0000-0000-00000000000b'))::text), '0', 'manager B sees own (empty) list');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a6');
select zm_test.expect_error($$select public.delivery_driver_private_view(current_setting('zm.d1')::uuid)$$, 'stranger reading private details');

-- Delivery admin can look at private details (audited) but cannot approve.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a5', 'aal2');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'approve', null)$$, 'delivery admin approving');
select zm_test.expect_equal((select public.delivery_driver_private_view(current_setting('zm.d1')::uuid) ->> 'identity_number'), '123456/10/1', 'admin can see identity number');

-- Manager A decides.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_equal((select jsonb_array_length(public.delivery_driver_list('c0000000-0000-0000-0000-00000000000a', 'pending'))::text), '1', 'manager sees pending');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'suspend', 'too early')$$, 'suspending a pending driver');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'reject', null)$$, 'rejecting without reason');
select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'approve', null);
select zm_test.expect_equal((select public.delivery_driver_private_view(current_setting('zm.d1')::uuid) ->> 'licence_number'), 'L123', 'manager sees licence');

-- Approved driver goes available, then is suspended: forced offline, cannot come back by themselves.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
select public.delivery_driver_set_availability('available');
select zm_test.expect_equal((select public.delivery_driver_mine() ->> 'availability'), 'available', 'driver is available');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a5', 'aal2');
select zm_test.expect_error($$select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'suspend', '')$$, 'suspend without reason');
select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'suspend', 'complaint');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
select zm_test.expect_equal((select public.delivery_driver_mine() ->> 'availability'), 'offline', 'suspension forces offline');
select zm_test.expect_error($$select public.delivery_driver_set_availability('available')$$, 'suspended driver going available');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select public.delivery_driver_review(current_setting('zm.d1')::uuid, 'reactivate', null);
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
select public.delivery_driver_set_availability('available');

-- Audit: every decision and every look at private details is recorded for the company.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_equal((select string_agg(a ->> 'action', ',' order by a ->> 'action') from jsonb_array_elements(public.delivery_audit_list('c0000000-0000-0000-0000-00000000000a')) a
   where a ->> 'action' like 'driver.%'), 'driver.apply,driver.approve,driver.invite,driver.private_viewed,driver.private_viewed,driver.reactivate,driver.suspend', 'driver audit trail');

-- Rejected driver can apply again elsewhere, but only with a new invitation each time.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000a4');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a4');
select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000a','Driver Two','0972000002',null,'bicycle',null,'passport','P1234567',null,null,'Dad','0973000002','00000000-0000-0000-0000-0000000000a4/photo.jpg','00000000-0000-0000-0000-0000000000a4/id.jpg',null,null,array[:loc::int]) as d2 \gset
select set_config('zm.d2', :'d2', false);
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select public.delivery_driver_review(current_setting('zm.d2')::uuid, 'reject', 'photo unclear');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a4');
select zm_test.expect_error($$select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000b','Driver Two','0972000002',null,'bicycle',null,'passport','P1234567',null,null,'Dad','0973000002','00000000-0000-0000-0000-0000000000a4/photo.jpg','00000000-0000-0000-0000-0000000000a4/id.jpg',null,null,array[1])$$, 'second company without an invitation');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2');
select public.delivery_driver_invite('c0000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000a4');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a4');
select public.delivery_driver_register('c0000000-0000-0000-0000-00000000000b','Driver Two','0972000002',null,'bicycle',null,'passport','P1234567',null,null,'Dad','0973000002','00000000-0000-0000-0000-0000000000a4/photo.jpg','00000000-0000-0000-0000-0000000000a4/id.jpg',null,null,array[:loc::int]);

-- Documents: a driver can upload to their own folder only; the manager of their company can read; other companies cannot.
select zm_test.act_as('00000000-0000-0000-0000-0000000000a3');
insert into storage.objects (bucket_id, name, owner) values ('delivery-documents', '00000000-0000-0000-0000-0000000000a3/id.jpg', '00000000-0000-0000-0000-0000000000a3');
select zm_test.expect_error($$insert into storage.objects (bucket_id, name, owner) values ('delivery-documents', '00000000-0000-0000-0000-0000000000a4/id.jpg', '00000000-0000-0000-0000-0000000000a3')$$, 'upload into someone elses folder');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a1');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'delivery-documents'), '1', 'manager A can see the driver file');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a2');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'delivery-documents'), '0', 'manager B cannot see it');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a6');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'delivery-documents'), '0', 'stranger cannot see it');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: delivery drivers m2'; end $$;
rollback;
