
-- Migration 0063: moderation depth. One transaction, rolled back.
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
create function zm_test.rid(p_title text, p_only_second boolean default false) returns uuid language sql security definer as $$
  select r.id from public.listing_reviews r join public.listings l on l.id = r.listing_id
   where l.title = p_title and (not p_only_second or r.second_review = 'needed') order by r.created_at desc limit 1 $$;
create function zm_test.pid() returns uuid language sql security definer as $$ select id from public.listing_proof_requests order by created_at desc limit 1 $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

\set S '00000000-0000-0000-0000-0000000000b1'
\set T '00000000-0000-0000-0000-0000000000b2'
\set M1 '00000000-0000-0000-0000-0000000000c1'
\set M2 '00000000-0000-0000-0000-0000000000c2'
\set SUP '00000000-0000-0000-0000-0000000000c3'
\set BUYER '00000000-0000-0000-0000-0000000000d1'

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  (:'S', 's@example.test', '{"display_name":"Seller Sam"}', now()),
  (:'T', 't@example.test', '{"display_name":"Seller Tia"}', now()),
  (:'M1', 'm1@example.test', '{"display_name":"Mod One"}', now()),
  (:'M2', 'm2@example.test', '{"display_name":"Mod Two"}', now()),
  (:'SUP', 'sup@example.test', '{"display_name":"Support Sue"}', now()),
  (:'BUYER', 'buyer@example.test', '{"display_name":"Buyer Bo"}', now());
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000c4', 'ta@example.test', '{"display_name":"Tech Ann"}', now());
insert into public.admin_roles (user_id, role) values (:'M1', 'moderator'), (:'M2', 'moderator'), (:'SUP', 'support');
insert into public.locations (province, town, area) values ('Lusaka', 'Lusaka', 'Depth Area') on conflict do nothing;
insert into public.profile_contacts (user_id, phone) values (:'S', '+260971234567') on conflict (user_id) do update set phone = excluded.phone;
update public.platform_settings set value = 'true' where key = 'moderation.review_every_listing';

create function pg_temp.post(p_seller uuid, p_title text, p_price numeric default 100) returns uuid
language plpgsql as $$
declare new_id uuid;
begin
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status)
  select p_seller, c.id, l.id, p_title, 'A plain, harmless item', p_price, 'new', 'draft'
    from public.categories c, public.locations l where c.slug = 'electronics' and l.area = 'Depth Area'
  returning id into new_id;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  return new_id;
end $$;
create function pg_temp.lid(p_title text) returns uuid language sql as $$ select id from public.listings where title = p_title $$;
create function pg_temp.st(p_title text) returns text language sql as $$ select moderation_status::text || '/' || coalesce(review_kind, '-') from public.listings where title = p_title $$;
grant execute on function pg_temp.lid(text), pg_temp.st(text) to authenticated, anon;
select pg_temp.post(:'S', 'L-approve'); select pg_temp.post(:'S', 'L-changes'); select pg_temp.post(:'S', 'L-reject');
select pg_temp.post(:'S', 'L-proof'); select pg_temp.post(:'S', 'L-flag');

-- ===== reasons =====
select zm_test.act_as(:'S');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.moderation_reason_list()) e where e->>'kind' = 'reject'), '7', 'seven turn-down reasons');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.moderation_reason_list()) e where e->>'kind' = 'changes'), '7', 'seven change reasons');

-- ===== who may review =====
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved')$q$, (select id from public.listings where title = 'L-approve')), 'a seller cannot review');
select zm_test.act_as(:'M1', 'aal1');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved')$q$, (select id from public.listings where title = 'L-approve')), 'staff without two-step sign-in cannot review');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved')$q$, (select id from public.listings where title = 'L-approve')), 'support cannot review listings');

-- ===== approve needs every check =====
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, null, '{"photos_real":true,"title_matches":true,"price_realistic":true}')$q$, (select id from public.listings where title = 'L-approve')), 'one check missing');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved')$q$, (select id from public.listings where title = 'L-approve')), 'no checklist');
select public.review_listing((select id from public.listings where title = 'L-approve'), 'approved', null, null,
  '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}');
select zm_test.expect_equal((select moderation_status::text from public.listings where title = 'L-approve'), 'approved', 'approved');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, null, '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, (select id from public.listings where title = 'L-approve')), 'cannot decide twice');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.listing_reviews where listing_id = pg_temp.lid('L-approve') and decision = 'approved' and reviewer_id = :'M1'), '1', 'review recorded');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = :'S' and type = 'listing.reviewed'), '1', 'seller told');
select zm_test.expect_equal((select count(*)::text from public.audit_logs where action = 'listing.reviewed'), '1', 'decision audited');

-- ===== needs changes: reason required, seller answers, back to the queue =====
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'changes_requested')$q$, pg_temp.lid('L-changes')), 'a reason is required');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'changes_requested', 'fake_photo')$q$, pg_temp.lid('L-changes')), 'a turn-down reason is not a change reason');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'changes_requested', 'other_changes', 'short')$q$, pg_temp.lid('L-changes')), 'other needs an explanation');
select public.review_listing(pg_temp.lid('L-changes'), 'changes_requested', 'photos_unclear', 'Show the front and back');
select zm_test.expect_equal(pg_temp.st('L-changes'), 'rejected/changes_requested', 'needs changes state');
select zm_test.expect_equal((select moderation_note from public.listings where title = 'L-changes'), 'Photos are unclear or do not show the item: Show the front and back', 'seller sees reason and note');
select zm_test.act_as(:'T');
select zm_test.expect_error(format($q$select public.listing_resubmit(%L)$q$, pg_temp.lid('L-changes')), 'someone else cannot resubmit');
select zm_test.act_as(:'S');
select public.listing_resubmit(pg_temp.lid('L-changes'), 'Added two clearer photos');
select zm_test.expect_equal(pg_temp.st('L-changes'), 'pending/-', 'back in the queue');
select zm_test.expect_error(format($q$select public.listing_resubmit(%L)$q$, pg_temp.lid('L-changes')), 'cannot resubmit twice');

-- ===== turn down + second review for an ID-verified seller =====
select zm_test.act_as_admin();
update public.profiles set verification_level = 'identity_verified' where id = :'S';
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'rejected', 'other_reject')$q$, pg_temp.lid('L-reject')), 'other needs an explanation');
select public.review_listing(pg_temp.lid('L-reject'), 'rejected', 'scam_price', 'Far below the usual price');
select zm_test.expect_equal(pg_temp.st('L-reject'), 'rejected/rejected', 'turned down');
select zm_test.expect_equal(jsonb_array_length(public.second_review_queue())::text, '0', 'the reviewer does not see their own decision in the second-review queue');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error($q$select public.second_review_queue()$q$, 'support cannot');
select zm_test.act_as(:'M2', 'aal2');
select zm_test.expect_equal(jsonb_array_length(public.second_review_queue())::text, '1', 'second moderator sees it');
select zm_test.expect_error(format($q$select public.second_review_decide(%L, true, 'x')$q$, zm_test.rid('L-reject')), 'note too short');
select public.second_review_decide(zm_test.rid('L-reject'), false, 'The price is normal for this item');
select zm_test.expect_equal(pg_temp.st('L-reject'), 'pending/-', 'overturned: back to a person');
select zm_test.act_as_admin();
select zm_test.expect_equal((select second_review from public.listing_reviews where listing_id = pg_temp.lid('L-reject')), 'overturned', 'second review recorded');

-- A reviewer cannot be their own second reviewer
select zm_test.act_as(:'M1', 'aal2');
select public.review_listing(pg_temp.lid('L-reject'), 'rejected', 'fake_photo');
select zm_test.expect_error(format($q$select public.second_review_decide(%L, true, 'agree with it')$q$, zm_test.rid('L-reject', true)), 'same moderator cannot confirm');
select zm_test.act_as(:'M2', 'aal2');
select public.second_review_decide(zm_test.rid('L-reject', true), true, 'Photos clearly not the item');
select zm_test.expect_equal(pg_temp.st('L-reject'), 'rejected/rejected', 'confirmed stays turned down');

-- ===== proof of ownership =====
select zm_test.act_as(:'S');
select zm_test.expect_error(format($q$select public.proof_request(%L, 'serial_or_imei')$q$, pg_temp.lid('L-proof')), 'a seller cannot ask for proof');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.proof_request(%L, 'passport')$q$, pg_temp.lid('L-proof')), 'unknown kind');
select public.proof_request(pg_temp.lid('L-proof'), 'serial_or_imei', 'Send the IMEI from Settings');
select zm_test.expect_error(format($q$select public.proof_request(%L, 'receipt_or_invoice')$q$, pg_temp.lid('L-proof')), 'one open request at a time');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, null, '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, pg_temp.lid('L-proof')), 'cannot approve while proof is pending');
select zm_test.act_as(:'T');
select zm_test.expect_equal(coalesce(public.proof_my(pg_temp.lid('L-proof'))::text, 'none'), 'none', 'others do not see the request');
select zm_test.act_as(:'S');
select zm_test.expect_equal(public.proof_my(pg_temp.lid('L-proof')) ->> 'status', 'open', 'seller sees the request');
select zm_test.expect_error(format($q$select public.proof_submit(%L, 'x')$q$, (public.proof_my(pg_temp.lid('L-proof')) ->> 'id')::uuid), 'answer too short');
select zm_test.act_as(:'T');
select zm_test.expect_error(format($q$select public.proof_submit(%L, 'My answer is here')$q$, zm_test.pid()), 'someone else cannot answer');
select zm_test.act_as(:'S');
select public.proof_submit((public.proof_my(pg_temp.lid('L-proof')) ->> 'id')::uuid, 'IMEI 123456789012345');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.proof_decide(%L, false)$q$, zm_test.pid()), 'refusing needs a reason');
select public.proof_decide(zm_test.pid(), true, 'IMEI matches the photo');
select public.review_listing(pg_temp.lid('L-proof'), 'approved', null, null, '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}');
select zm_test.expect_equal(pg_temp.st('L-proof'), 'approved/-', 'approved after proof');
-- An unanswered request expires
select zm_test.act_as_admin();
select pg_temp.post(:'S', 'L-proof2');
select zm_test.act_as(:'M1', 'aal2');
select public.proof_request(pg_temp.lid('L-proof2'), 'dated_note_photo');
select zm_test.act_as_admin();
update public.listing_proof_requests set expires_at = now() - interval '1 day' where listing_id = pg_temp.lid('L-proof2');
select zm_test.act_as(:'S');
select zm_test.expect_equal(public.proof_my(pg_temp.lid('L-proof2')) ->> 'status', 'expired', 'unanswered request expires');
select zm_test.act_as(:'M1', 'aal2');
select public.review_listing(pg_temp.lid('L-proof2'), 'rejected', 'proof_missing');
select zm_test.expect_equal(pg_temp.st('L-proof2'), 'rejected/rejected', 'turned down for missing proof');

-- ===== matching photos need a written check =====
select zm_test.act_as_admin();
insert into public.listing_image_flags (image_id, listing_id, other_listing_id, content_hash)
  select i.id, pg_temp.lid('L-flag'), pg_temp.lid('L-approve'), 'abc' from public.listing_images i where i.listing_id = pg_temp.lid('L-flag');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal(jsonb_array_length(public.listing_review_context(pg_temp.lid('L-flag')) -> 'matching_photos')::text, '1', 'context shows the match');
select zm_test.expect_error(format($q$select public.review_listing(%L, 'approved', null, null, '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}')$q$, pg_temp.lid('L-flag')), 'matching photo needs a note');
select public.review_listing(pg_temp.lid('L-flag'), 'approved', null, 'Checked: seller owns both items, two units', '{"photos_real":true,"title_matches":true,"price_realistic":true,"category_right":true}');
select zm_test.act_as_admin();
select zm_test.expect_equal((select status from public.listing_image_flags where listing_id = pg_temp.lid('L-flag')), 'dismissed', 'flag closed by the approval');

-- A new listing with a matching photo waits even when review-everything is off
update public.platform_settings set value = 'false' where key = 'moderation.review_every_listing';
select pg_temp.post(:'T', 'T-plain');
select zm_test.expect_equal(pg_temp.st('T-plain'), 'approved/-', 'plain listing approved when review-everything is off');
update public.listings set status = 'draft' where title = 'T-plain';
insert into public.listing_image_flags (image_id, listing_id, other_listing_id, content_hash)
  select i.id, pg_temp.lid('T-plain'), pg_temp.lid('L-approve'), 'def' from public.listing_images i where i.listing_id = pg_temp.lid('T-plain');
update public.listings set status = 'active' where title = 'T-plain';
select zm_test.expect_equal(pg_temp.st('T-plain'), 'pending/-', 'matching photo sends it to a person');
update public.platform_settings set value = 'true' where key = 'moderation.review_every_listing';

-- ===== call / message check =====
select zm_test.act_as(:'S');
select zm_test.expect_error(format($q$select public.listing_check_number(%L)$q$, pg_temp.lid('L-approve')), 'a seller cannot read numbers');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_equal(public.listing_check_number(pg_temp.lid('L-approve')), '+260971234567', 'support gets the number');
select zm_test.expect_error(format($q$select public.listing_check_record(%L, 'fax', 'confirmed')$q$, pg_temp.lid('L-approve')), 'unknown method');
select public.listing_check_record(pg_temp.lid('L-approve'), 'call', 'confirmed', 'Owner confirmed the item');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal(jsonb_array_length(public.listing_review_context(pg_temp.lid('L-approve')) -> 'checks')::text, '1', 'the check shows on the review card');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.audit_logs where action = 'listing.contact_viewed'), '1', 'viewing a number is audited');

-- ===== trust =====
select zm_test.expect_equal(public.seller_is_trusted(:'S')::text, 'false', 'no sales yet: not trusted');
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw, status, fulfilment)
  select pg_temp.lid('L-approve'), :'BUYER', :'S', 'Buyer Bo', 'Seller Sam', 'Item ' || g, 50, 'completed', 'collection' from generate_series(1, 5) g;
select zm_test.expect_equal(public.seller_is_trusted(:'S')::text, 'true', 'ID verified with five sales: trusted');
-- Switch off: still reviewed
select pg_temp.post(:'S', 'S-plain-off');
select zm_test.expect_equal(pg_temp.st('S-plain-off'), 'pending/-', 'trusted seller still reviewed while the switch is off');
-- Switch on: plain listing approved at once, high value still reviewed
update public.platform_settings set value = 'true' where key = 'moderation.trusted_skip_review';
select pg_temp.post(:'S', 'S-plain-on');
select zm_test.expect_equal(pg_temp.st('S-plain-on'), 'approved/-', 'trusted seller approved at once');
select zm_test.expect_equal((select review_path from public.listings where title = 'S-plain-on'), 'auto_trusted', 'marked as automatic');
select zm_test.expect_equal((select count(*)::text from public.listing_reviews where listing_id = pg_temp.lid('S-plain-on') and automatic and reviewer_id is null), '1', 'automatic approval recorded');
select pg_temp.post(:'S', 'S-expensive', 20000);
select zm_test.expect_equal(pg_temp.st('S-expensive'), 'pending/-', 'high value always reviewed');
select pg_temp.post(:'T', 'T-plain-on');
select zm_test.expect_equal(pg_temp.st('T-plain-on'), 'pending/-', 'a seller who is not trusted is reviewed');

-- ===== audit sample =====
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.audit_sample(30)) e where e->>'title' = 'S-plain-on' and (e->>'automatic')::boolean), '1', 'automatic approvals are sampled');
select zm_test.expect_equal((select count(*)::text from jsonb_array_elements(public.audit_sample(30)) e where e->>'title' = 'L-approve'), '0', 'own approvals are not sampled');
select zm_test.expect_error(format($q$select public.audit_decide(%L, false)$q$, zm_test.rid('S-plain-on')), 'a failed audit needs a note');
select public.audit_decide(zm_test.rid('S-plain-on'), false, 'Photos do not match the title');
select zm_test.expect_equal(pg_temp.st('S-plain-on'), 'pending/-', 'failed audit sends it back');
select zm_test.expect_error(format($q$select public.audit_decide(%L, true)$q$, zm_test.rid('S-plain-on')), 'cannot audit twice');
select zm_test.expect_error(format($q$select public.audit_decide(%L, true)$q$, zm_test.rid('L-approve')), 'own approval cannot be audited by its reviewer');
select zm_test.act_as(:'M2', 'aal2');
select public.audit_decide(zm_test.rid('L-approve'), true, 'Looks right');

-- ===== confirmed problems tighten the checks =====
select zm_test.act_as_admin();
update public.platform_settings set value = 'false' where key = 'moderation.trusted_skip_review';
select pg_temp.post(:'S', 'S-live');
update public.listings set moderation_status = 'approved' where title = 'S-live';
insert into public.reports (reporter_id, target_type, target_id, reason) values
  (:'BUYER', 'listing', pg_temp.lid('S-live'), 'scam_or_fake'),
  (:'BUYER', 'listing', pg_temp.lid('S-live'), 'counterfeit_or_stolen'),
  (:'BUYER', 'listing', pg_temp.lid('S-live'), 'harassment');
select zm_test.act_as(:'M1', 'aal2');
select public.resolve_report((select id from public.reports where reason = 'harassment'), 'actioned', 'Harassment, not a seller fault');
select zm_test.act_as_admin();
select zm_test.expect_equal(public.seller_recent_problems(:'S')::text, '0', 'harassment does not count against the seller');
select zm_test.act_as(:'M1', 'aal2');
select public.resolve_report((select id from public.reports where reason = 'scam_or_fake'), 'actioned', 'Confirmed fake');
select zm_test.act_as_admin();
select zm_test.expect_equal(public.seller_recent_problems(:'S')::text, '1', 'one confirmed problem');
select zm_test.expect_equal((select always_review::text from public.profiles where id = :'S'), 'false', 'below the threshold nothing changes');
select zm_test.expect_equal(pg_temp.st('S-live'), 'approved/-', 'live listing untouched');
select zm_test.act_as(:'M1', 'aal2');
select public.resolve_report((select id from public.reports where reason = 'counterfeit_or_stolen'), 'actioned', 'Confirmed counterfeit');
select zm_test.act_as_admin();
select zm_test.expect_equal((select always_review::text from public.profiles where id = :'S'), 'true', 'threshold reached: always review');
select zm_test.expect_equal(pg_temp.st('S-live'), 'pending/-', 'their live listing goes back to a person');
select zm_test.expect_equal(public.seller_is_trusted(:'S')::text, 'false', 'no longer trusted');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = :'S' and type = 'listing.recheck'), '1', 'seller told');
-- Dismissed reports never count
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error($q$select public.dispute_seller_fault(gen_random_uuid(), 'fake_item')$q$, 'moderator cannot record dispute fault');
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error($q$select public.dispute_seller_fault(gen_random_uuid(), 'fake_item')$q$, 'unknown dispute');
select zm_test.expect_error($q$select public.dispute_seller_fault(gen_random_uuid(), 'rude')$q$, 'unknown kind');
select zm_test.act_as_admin();
insert into public.disputes (id, order_id, opened_by, reason, status)
  select '50000000-0000-0000-0000-000000000001', o.id, :'BUYER', 'Item not as described', 'open' from public.orders o where o.seller_id = :'S' limit 1;
select zm_test.act_as(:'SUP', 'aal2');
select public.dispute_seller_fault('50000000-0000-0000-0000-000000000001', 'not_as_described');
select public.dispute_seller_fault('50000000-0000-0000-0000-000000000001', 'not_as_described');
select zm_test.act_as_admin();
select zm_test.expect_equal(public.seller_recent_problems(:'S')::text, '3', 'dispute fault counted once');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($q$select public.seller_clear_review_flag(%L, 'ok')$q$, :'S'), 'a reason is required');
select public.seller_clear_review_flag(:'S', 'Resolved after a call with the seller');
select zm_test.act_as_admin();
select zm_test.expect_equal((select always_review::text from public.profiles where id = :'S'), 'false', 'flag cleared by a moderator');

-- ===== promotion hold =====
update public.platform_settings set value = '1' where key = 'promotion.enabled';
update public.platform_settings set value = '3' where key = 'promotion.min_sales';
select pg_temp.post(:'T', 'T-promo');
update public.listings set moderation_status = 'approved' where title = 'T-promo';
select zm_test.act_as(:'T');
select zm_test.expect_error($q$select public.promotion_request(pg_temp.lid('T-promo'), 7)$q$, 'no sales yet: promotion is held');
select zm_test.act_as_admin();
select pg_temp.post(:'S', 'S-promo');
update public.listings set moderation_status = 'approved' where title = 'S-promo';
select zm_test.act_as(:'S');
select public.promotion_request(pg_temp.lid('S-promo'), 7);
select zm_test.act_as_admin();
update public.promotion_requests set status = 'cancelled';
update public.profiles set always_review = true where id = :'S';
select zm_test.act_as(:'S');
select zm_test.expect_error($q$select public.promotion_request(pg_temp.lid('S-promo'), 7)$q$, 'a seller on always-review cannot promote');
select zm_test.act_as_admin();
update public.platform_settings set value = '0' where key = 'promotion.min_sales';
select zm_test.act_as(:'T');
select public.promotion_request(pg_temp.lid('T-promo'), 7);
select zm_test.act_as_admin();

-- ===== review rules can be read and changed from the app (0064) =====
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-0000000000c4', 'tech_admin');
select zm_test.act_as('00000000-0000-0000-0000-0000000000c4', 'aal2');
select zm_test.expect_equal(public.review_rules_status() ->> 'trusted_min_sales', '5', 'default trusted sales');
select zm_test.expect_error($q$select public.review_rule_set('moderation.nope', 1, 'testing it')$q$, 'unknown key');
select zm_test.expect_error($q$select public.review_rule_set('moderation.trusted_min_sales', 500, 'testing it')$q$, 'above the limit');
select zm_test.expect_error($q$select public.review_rule_set('moderation.trusted_skip_review', 2, 'testing it')$q$, 'a switch is 0 or 1');
select zm_test.expect_error($q$select public.review_rule_set('moderation.trusted_min_sales', 4, 'x')$q$, 'reason needed');
select public.review_rule_set('moderation.trusted_min_sales', 4, 'Smaller shops are trusted sooner');
select zm_test.expect_equal(public.review_rules_status() ->> 'trusted_min_sales', '4', 'saved');
select public.review_rule_set('moderation.trusted_skip_review', 1, 'Start the lighter touch');
select zm_test.expect_equal(public.review_rules_status() ->> 'trusted_skip_review', 'true', 'switch on reads as true');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal(public.review_rules_status() ->> 'proof_days', '7', 'moderators can read');
select zm_test.expect_error($q$select public.review_rule_set('moderation.proof_days', 3, 'testing it')$q$, 'moderators cannot change');
select zm_test.act_as(:'S');
select zm_test.expect_error($q$select public.review_rules_status()$q$, 'sellers cannot read');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from public.audit_logs where action = 'review_rule.set'), '2', 'changes audited');
select 'Moderation depth checks passed' as result;
rollback;
