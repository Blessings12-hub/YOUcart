-- Guided verification (migration 0096): the system supplies every question and works out the result.
-- Run against a local or staging database, never production.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/seller_onboarding.sql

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

create function zm_test.s(n integer) returns uuid language sql immutable as $$
  select ('00000000-0000-0000-0000-0000000001' || lpad(n::text, 2, '0'))::uuid
$$;


insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"display_name":"Applicant Anna"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"display_name":"Applicant Bwalya"}', now()),
  ('00000000-0000-0000-0000-00000000000c', 'c@example.test', '{"display_name":"Buyer Chanda"}', now()),
  ('00000000-0000-0000-0000-000000000051', 's1@example.test', '{"display_name":"Officer One"}', now()),
  ('00000000-0000-0000-0000-000000000052', 's2@example.test', '{"display_name":"Officer Two"}', now()),
  ('00000000-0000-0000-0000-000000000053', 's3@example.test', '{"display_name":"Officer Three"}', now()),
  ('00000000-0000-0000-0000-000000000054', 'm@example.test',  '{"display_name":"Moderator Mo"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-000000000051', 'support'), ('00000000-0000-0000-0000-000000000052', 'support'),
  ('00000000-0000-0000-0000-000000000053', 'support'), ('00000000-0000-0000-0000-000000000054', 'moderator');
update public.profiles set verification_level = 'contact_verified' where id in
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-00000000000c', '00000000-0000-0000-0000-000000000053');
update public.platform_settings set value = '1000' where key = 'rate_limit.verification_upload.max';
update public.platform_settings set value = '1000' where key = 'rate_limit.listing.max';
update public.prohibited_terms set is_active = false;

create temp table zm_ids (name text primary key, id uuid);
grant all on zm_ids to anon, authenticated, service_role;

create function zm_test.app_of(p_user uuid) returns uuid language sql security definer as $$
  select id from public.seller_applications where user_id = p_user order by (status in ('draft','submitted','under_review','additional_information_required')) desc, created_at desc limit 1 $$;
create function zm_test.status_of(p_user uuid) returns text language sql security definer as $$
  select status from public.seller_applications where user_id = p_user order by (status in ('draft','submitted','under_review','additional_information_required')) desc, created_at desc limit 1 $$;
create function zm_test.seller_status(p_user uuid) returns text language sql security definer as $$
  select seller_status from public.profiles where id = p_user $$;
create function zm_test.audits(p_action text) returns text language sql security definer as $$
  select count(*)::text from public.audit_logs where action = p_action $$;
create function zm_test.notes(p_user uuid, p_type text) returns text language sql security definer as $$
  select count(*)::text from public.notifications where user_id = p_user and type = p_type $$;

-- Setup helpers (run as the superuser): a document that is uploaded, scanned clean and waiting for review.
create function zm_test.doc(p_user uuid, p_kind text, p_scan text default 'clean') returns uuid language plpgsql security definer as $$
declare new_id uuid;
begin
  insert into public.verification_documents (owner_id, subject_type, subject_id, kind, storage_path, mime_type, size_bytes, scan_status, created_at)
  values (p_user, 'seller_application', zm_test.app_of(p_user), p_kind, p_user || '/seller/' || p_kind || '-' || gen_random_uuid() || '.jpg', 'image/jpeg', 1000, p_scan, clock_timestamp())
  returning id into new_id;
  return new_id;
end $$;
create function zm_test.nrc_docs(p_user uuid) returns void language plpgsql security definer as $$
begin
  perform zm_test.doc(p_user, 'id_front'); perform zm_test.doc(p_user, 'id_back'); perform zm_test.doc(p_user, 'selfie_with_id'); perform zm_test.doc(p_user, 'proof_of_address');
end $$;
create function zm_test.obj(p_path text, p_mime text default 'image/jpeg', p_size bigint default 1000) returns void language plpgsql security definer as $$
begin
  insert into storage.objects (bucket_id, name, metadata) values ('identity-documents', p_path, jsonb_build_object('mimetype', p_mime, 'size', p_size));
end $$;
create function zm_test.full_form(p_catalogue integer default 20, p_name text default 'Anna Mwansa') returns jsonb language sql as $$
  select jsonb_build_object('legal_name', p_name, 'nationality', 'Zambian', 'is_adult', true, 'id_type', 'nrc', 'id_number', '123456/10/1',
    'residential_address', 'Plot 5, Kabulonga Road, Lusaka', 'selling_location_id', (select id from public.locations where area = 'Kabulonga'),
    'category_ids', jsonb_build_array((select id from public.categories where slug = 'electronics')),
    'sourcing_type', 'local_purchase', 'sourcing_info', 'I buy phones and chargers from a licensed wholesaler in Lusaka.',
    'experience_level', 'one_to_three_years', 'experience_info', 'Sold at Soweto market', 'expected_catalogue_size', p_catalogue,
    'returns_arrangements', 'Seven day returns on unopened items.', 'customer_service_arrangements', 'I answer messages within a day.',
    'declarations', jsonb_build_object('sells_only_legal_goods', true, 'no_counterfeit_or_stolen', true, 'information_is_true', true, 'will_honour_returns', true))
$$;
-- A complete, submitted application with scanned documents.
create function zm_test.submitted(p_user uuid, p_catalogue integer default 20, p_name text default 'Anna Mwansa') returns void language plpgsql as $$
begin
  perform zm_test.act_as(p_user);
  perform public.seller_application_save(zm_test.full_form(p_catalogue, p_name));
  perform public.seller_agreement_accept((select version from public.seller_agreement_current()));
  perform public.seller_application_set_contact('+260971000111', 'call');
  perform zm_test.act_as_admin();
  perform zm_test.nrc_docs(p_user);
  perform zm_test.act_as(p_user);
  perform public.seller_application_submit();
  perform zm_test.act_as_admin();
end $$;
create function zm_test.q(p_sql text) returns text language plpgsql security definer as $$
declare r text; begin execute p_sql into r; return r; end $$;
create function zm_test.doc_id(p_user uuid, p_kind text default null) returns uuid language sql security definer as $$
  select id from public.verification_documents where owner_id = p_user and (p_kind is null or kind = p_kind) order by created_at limit 1 $$;
create function zm_test.due() returns uuid[] language sql security definer as $$
  select coalesce(array_agg(id), '{}') from public.verification_documents where purge_after < now() and deleted_at is null $$;

\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set O1 '00000000-0000-0000-0000-000000000051'
\set O2 '00000000-0000-0000-0000-000000000052'
\set MOD '00000000-0000-0000-0000-000000000054'
\set TECH '00000000-0000-0000-0000-000000000055'

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  (:'TECH', 'tech@example.test', '{"display_name":"Tech Tom"}', now());
insert into public.admin_roles (user_id, role) values (:'TECH', 'tech_admin');
update public.platform_settings set value = '1' where key = 'verification.require_scripts';
-- Tests spread answers over time; allow the test to adjust timestamps (the real rule is checked at the end).
alter table public.verification_session_answers disable trigger verification_session_answers_frozen;

-- Test helpers ------------------------------------------------------------------------------------------------------
create function zm_test.viewed(p_officer uuid, p_subject uuid, p_kind text) returns void language plpgsql security definer as $$
begin
  insert into public.audit_logs (actor_id, action, target_type, target_id, metadata)
  values (p_officer, 'document.viewed', 'user', p_officer::text, jsonb_build_object('subject_id', p_subject, 'kind', p_kind));
end $$;
create function zm_test.pace(p_session uuid) returns void language plpgsql security definer as $$
begin
  update public.verification_sessions set started_at = clock_timestamp() - interval '30 minutes' where id = p_session;
  update public.verification_session_answers a set answered_at = s.started_at + t.n * interval '30 seconds'
    from public.verification_sessions s, (select id, row_number() over (order by id) n from public.verification_session_answers where session_id = p_session) t
   where s.id = p_session and a.id = t.id and a.session_id = p_session;
end $$;
create function zm_test.answer_all(p_session uuid, p_answers jsonb) returns void language plpgsql as $$
declare k text; r jsonb;
begin
  select q ->> 'key' into k from jsonb_array_elements(public.verification_session_get(p_session) -> 'questions') q where not (q ->> 'answered')::boolean limit 1;
  while k is not null loop
    if not (p_answers ? k) then raise exception 'test has no answer for %', k; end if;
    r := public.verification_session_answer(p_session, k, p_answers ->> k);
    k := r ->> 'next';
  end loop;
end $$;
-- Runs a whole step like a careful officer: start, answer in order, take a realistic time, finish.
create function zm_test.guided(p_script text, p_subject uuid, p_answers jsonb, p_claim text default 'passed', p_slow boolean default true) returns jsonb
language plpgsql as $$
declare sid uuid;
begin
  sid := (public.verification_session_start(p_script, p_subject) ->> 'session')::uuid;
  perform zm_test.answer_all(sid, p_answers);
  if p_slow then perform zm_test.pace(sid); end if;
  return public.verification_session_finish(sid, p_claim);
end $$;
create function zm_test.outcome(p_script text, p_subject uuid) returns text language sql security definer as $$
  select outcome from public.verification_sessions where script = p_script and subject_id = p_subject and status = 'finished' order by finished_at desc limit 1 $$;
create function zm_test.listing(p_title text, p_desc text, p_cat text default 'electronics') returns uuid language plpgsql security definer as $$
declare new_id uuid;
begin
  alter table public.listings disable trigger user;
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  values ('00000000-0000-0000-0000-00000000000b', (select id from public.categories where slug = p_cat), (select id from public.locations where area = 'Kabulonga'),
          p_title, p_desc, 500, 'used_good', 'active', 'pending') returning id into new_id;
  alter table public.listings enable trigger user;
  return new_id;
end $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

-- ===== 1. A seller application, claimed =====
select zm_test.submitted(:'A');
select zm_test.act_as(:'O1', 'aal2');
select public.seller_application_claim(zm_test.app_of(:'A'));

-- Nobody can record calls, checks or interviews the old way any more.
select zm_test.expect_error(format($q$select public.verification_record_contact('seller_application', %L, 'applicant', 'identity_confirmed', 'spoke to the applicant')$q$, zm_test.app_of(:'A')), 'direct call record refused');
select zm_test.expect_error(format($q$select public.seller_application_record_check(%L, 'name_matches_id', 'passed', 'looks right to me')$q$, zm_test.app_of(:'A')), 'direct check refused');
select zm_test.expect_error(format($q$select public.seller_application_record_interview(%L, 'phone', 'passed', '[{"q":"a","a":"b"}]', 'fine')$q$, zm_test.app_of(:'A')), 'direct interview refused');

-- Only staff can use the steps.
select zm_test.act_as(:'A');
select zm_test.expect_error(format($q$select public.verification_session_start('seller_call', %L)$q$, zm_test.app_of(:'A')), 'applicants cannot run steps');
select zm_test.act_as(:'O1', 'aal2');

-- ===== 2. Documents: must be opened first, and are compared with the application =====
select zm_test.expect_error(format($q$select public.verification_session_start('seller_interview', %L)$q$, zm_test.app_of(:'A')), 'interview only for higher risk');
select zm_test.q(format($q$select public.verification_session_start('seller_docs', %L)::text$q$, zm_test.app_of(:'A')));
select zm_test.expect_error(format($q$select public.verification_session_answer((select id from public.verification_sessions where script = 'seller_docs' and subject_id = %L), 'id_number', '123456101')$q$, zm_test.app_of(:'A')), 'cannot skip ahead');
select zm_test.expect_error(format($q$select public.verification_session_answer((select id from public.verification_sessions where script = 'seller_docs' and subject_id = %L), 'id_name', 'Anna Mwansa')$q$, zm_test.app_of(:'A')), 'must open the document first');
select zm_test.viewed(:'O1', zm_test.app_of(:'A'), 'id_front');
select zm_test.viewed(:'O1', zm_test.app_of(:'A'), 'selfie_with_id');
select zm_test.viewed(:'O1', zm_test.app_of(:'A'), 'proof_of_address');
select zm_test.expect_error(format($q$select public.verification_session_answer((select id from public.verification_sessions where script = 'seller_docs' and subject_id = %L), 'id_name', 'x')$q$, zm_test.app_of(:'A')), 'answer too short');
select zm_test.expect_equal((zm_test.guided('seller_docs', zm_test.app_of(:'A'), jsonb_build_object(
  'id_name', 'Anna Mwansa', 'id_number', '123456/10/1', 'selfie_same', 'yes', 'selfie_clear', 'yes', 'edited', 'no', 'unreadable', 'no',
  'proof_name', 'ANNA  MWANSA', 'proof_place', 'Kabulonga Road', 'proof_date', (current_date - 10)::text)) ->> 'outcome'), 'passed', 'documents that match pass');
select zm_test.expect_equal(zm_test.q(format($q$select public.seller_check_passed(%L, 'name_matches_id')::text$q$, zm_test.app_of(:'A'))), 'true', 'name check recorded as passed');
select zm_test.expect_equal(zm_test.q(format($q$select public.seller_check_passed(%L, 'address_proof_recent')::text$q$, zm_test.app_of(:'A'))), 'true', 'date check recorded as passed');

-- ===== 3. Calls: the system compares what was said with the application, in either name order =====
select zm_test.expect_equal((zm_test.guided('seller_call', zm_test.app_of(:'A'), jsonb_build_object(
  'who', 'applicant', 'consent', 'yes', 'name', 'Mwansa Anna', 'id_type', 'nrc', 'id_tail', '6101', 'area', 'Kabulonga', 'what', 'electronics',
  'count', '25', 'sourcing', 'local_purchase', 'helped', 'no', 'truth', 'yes', 'prompted', 'no')) ->> 'outcome'), 'passed', 'a matching call passes');
select zm_test.expect_equal(zm_test.q(format($q$select public.verification_contact_confirmed('seller_application', %L, 'applicant')::text$q$, zm_test.app_of(:'A'))), 'true', 'the identity call is recorded');

-- A call nobody answered
select zm_test.act_as(:'O1', 'aal2');
select zm_test.expect_equal((zm_test.guided('seller_call', zm_test.app_of(:'A'), jsonb_build_object('who', 'no_answer'), 'inconclusive', false) ->> 'outcome'), 'not_reached', 'no answer is recorded as not reached');
select zm_test.expect_equal(zm_test.q(format($q$select outcome from public.verification_contact_checks where subject_id = %L order by called_at desc limit 1$q$, zm_test.app_of(:'A'))), 'unreachable', 'and logged as unreachable');

-- ===== 3b. The longer interview, for a higher-risk application =====
select zm_test.act_as_admin();
create function zm_test.sesc(p_app uuid, p_on boolean) returns void language sql security definer as $$
  update public.seller_applications set escalated = p_on where id = p_app $$;
grant execute on function zm_test.sesc(uuid, boolean) to authenticated;
select zm_test.sesc(zm_test.app_of(:'A'), true);
select zm_test.act_as(:'O1', 'aal2');
select zm_test.expect_equal((zm_test.guided('seller_interview', zm_test.app_of(:'A'), jsonb_build_object(
  'who', 'applicant', 'consent', 'yes', 'name', 'Anna Mwansa', 'sourcing', 'local_purchase', 'supplier', 'Soweto Market traders', 'last_cost', '200',
  'fault', 'refund', 'banned_aware', 'yes', 'wont_sell', 'Stolen phones', 'delivery', 'meet', 'prompted', 'no')) ->> 'outcome'), 'passed', 'the seller interview passes');
select zm_test.expect_equal(zm_test.q(format($q$select outcome from public.verification_interviews where subject_id = %L order by conducted_at desc limit 1$q$, zm_test.app_of(:'A'))), 'passed', 'and is recorded as an interview');
select zm_test.sesc(zm_test.app_of(:'A'), false);
select zm_test.act_as(:'O1', 'aal2');

-- ===== 4. A wrong answer fails the step, claiming "passed" is caught, and the same officer cannot just retry =====
select zm_test.act_as_admin();
update public.profiles set verification_level = 'contact_verified' where id = :'B';
select zm_test.submitted(:'B', 20, 'Bwalya Zulu');
select zm_test.act_as(:'O1', 'aal2');
select public.seller_application_claim(zm_test.app_of(:'B'));
select zm_test.expect_equal((zm_test.guided('seller_call', zm_test.app_of(:'B'), jsonb_build_object(
  'who', 'applicant', 'consent', 'yes', 'name', 'Peter Phiri', 'id_type', 'nrc', 'id_tail', '6101', 'area', 'Kabulonga', 'what', 'electronics',
  'count', '25', 'sourcing', 'local_purchase', 'helped', 'no', 'truth', 'yes', 'prompted', 'no'), 'passed') ->> 'outcome'), 'failed', 'a wrong name fails the call even though the officer said passed');
select zm_test.expect_equal(zm_test.q(format($q$select conflict::text from public.verification_sessions where subject_id = %L and status = 'finished'$q$, zm_test.app_of(:'B'))), 'true', 'the conflict is kept');
select zm_test.expect_equal(zm_test.q(format($q$select count(*)::text from public.notifications where user_id = %L and category = 'staff' and type = 'verification.conflict'$q$, :'TECH')), '1', 'tech admin is alerted');
select zm_test.expect_equal(zm_test.q(format($q$select outcome from public.verification_contact_checks where subject_id = %L order by called_at desc limit 1$q$, zm_test.app_of(:'B'))), 'identity_not_confirmed', 'logged as not confirmed');
select zm_test.expect_error(format($q$select public.verification_session_start('seller_call', %L)$q$, zm_test.app_of(:'B')), 'same officer cannot retry a failed step');
select zm_test.expect_error(format($q$select public.seller_application_decide(%L, 'approve', 'looks fine to me')$q$, zm_test.app_of(:'B')), 'cannot approve after a failed call');

-- ===== 5. Fixed requests: staff cannot type their own questions =====
select zm_test.expect_error(format($q$select public.seller_application_request_info(%L, 'What is your mother''s maiden name?', '{}')$q$, zm_test.app_of(:'A')), 'free-typed request refused');
select public.seller_application_request_info(zm_test.app_of(:'A'),
  'Please send a clearer proof of address showing your name and address, dated in the last 3 months. (the date is cut off)', '{proof_of_address}');
select zm_test.expect_equal(zm_test.q('select jsonb_array_length(public.verification_request_options(''seller_application''))::text'), '7', 'seven standard seller requests');

-- ===== 6. Listings =====
select zm_test.act_as_admin();
select zm_test.q('select zm_test.listing(''Samsung phone'', ''Good phone, battery fine'')::text');
select zm_test.q('select zm_test.listing(''Laptop for sale'', ''Call me on 0971 234 567 to buy'')::text');
create temp table zm_l (n text primary key, id uuid);
grant all on zm_l to anon, authenticated, service_role;
insert into zm_l select 'clean', id from public.listings where title = 'Samsung phone';
insert into zm_l select 'contact', id from public.listings where title = 'Laptop for sale';
insert into zm_l select 'fast', zm_test.listing('Radio', 'Old radio, works well');

select zm_test.act_as(:'MOD', 'aal2');
-- Approving without a guided review is refused.
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, 'ok', '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, (select id from zm_l where n = 'clean')), 'cannot approve without the guided review');
-- A review where the moderator says "no contact details" but the words contain a phone number fails.
select zm_test.expect_equal((zm_test.guided('listing_review', (select id from zm_l where n = 'contact'), jsonb_build_object(
  'photos', 'yes', 'own_photos', 'yes', 'category', 'electronics', 'condition', 'used_good', 'price', 'fair', 'contact', 'no', 'banned', 'no', 'people', 'no')) ->> 'outcome'),
  'failed', 'missed phone number is caught');
select zm_test.expect_equal(zm_test.q(format($q$select suggested_reason from public.verification_sessions where subject_id = %L and status = 'finished'$q$, (select id from zm_l where n = 'contact'))), 'contact_in_text', 'with the right reason suggested');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, 'ok', '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, (select id from zm_l where n = 'contact')), 'cannot approve after a failed review');
-- Wrong category is caught (a phone shown as clothing).
select zm_test.expect_equal((zm_test.guided('listing_review', (select id from zm_l where n = 'clean'), jsonb_build_object(
  'photos', 'yes', 'own_photos', 'yes', 'category', 'fashion', 'condition', 'used_good', 'price', 'fair', 'contact', 'no', 'banned', 'no', 'people', 'no'), 'passed') ->> 'outcome'),
  'failed', 'wrong category is caught');
select zm_test.act_as(:'MOD', 'aal2');
-- A clean listing, but the moderator is too quick: inconclusive, so it cannot be approved.
select zm_test.expect_equal((zm_test.guided('listing_review', (select id from zm_l where n = 'fast'), jsonb_build_object(
  'photos', 'yes', 'own_photos', 'yes', 'category', 'electronics', 'condition', 'used_good', 'price', 'fair', 'contact', 'no', 'banned', 'no', 'people', 'no'), 'passed', false) ->> 'outcome'),
  'inconclusive', 'finishing in seconds is not accepted');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, 'ok', '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, (select id from zm_l where n = 'fast')), 'cannot approve after an inconclusive review');
select zm_test.expect_equal((zm_test.guided('listing_review', (select id from zm_l where n = 'fast'), jsonb_build_object(
  'photos', 'yes', 'own_photos', 'yes', 'category', 'electronics', 'condition', 'used_good', 'price', 'fair', 'contact', 'no', 'banned', 'no', 'people', 'no'), 'passed') ->> 'outcome'),
  'passed', 'a careful second attempt passes');
select public.review_listing((select id from zm_l where n = 'fast'), 'approved', null, 'ok', '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}');
select zm_test.expect_equal(zm_test.q(format($q$select moderation_status::text from public.listings where id = %L$q$, (select id from zm_l where n = 'fast'))), 'approved', 'approved after a passing guided review');
select zm_test.act_as_admin();
select 'Guided verification checks passed' as result;
rollback;
