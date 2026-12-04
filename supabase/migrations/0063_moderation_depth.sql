-- Moderation depth: reasons, "needs changes", checklist, trust, proof of ownership, call checks,
-- promotion hold, seller risk, second review and audit.
-- Nothing here removes a rule that already exists. The one switch that changes how many listings people review
-- ('moderation.trusted_skip_review') is OFF until staff turn it on.

-- ---------------------------------------------------------------------------
-- 0. Settings (all editable by staff in the switches screen)
-- ---------------------------------------------------------------------------
insert into public.platform_settings (key, value, note) values
  ('moderation.trusted_skip_review', 'false', 'On: a plain listing from a trusted seller is approved at once and joins the audit sample. Off: a person reviews every listing.'),
  ('moderation.trusted_min_sales', '5', 'Completed sales a seller needs before counting as trusted (they must also be ID verified with no recent problems).'),
  ('moderation.risk_threshold', '2', 'Staff-confirmed problems in 90 days that put a seller on "always review" and send their live listings back to the queue.'),
  ('moderation.proof_days', '7', 'Days a seller has to answer a proof-of-ownership request.'),
  ('promotion.min_sales', '3', 'Completed sales a seller needs before they can buy or be given a promotion. 0 turns this off.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Reasons moderators choose from
-- ---------------------------------------------------------------------------
create table public.moderation_reasons (
  code text primary key,
  kind text not null check (kind in ('reject', 'changes')),
  label text not null check (char_length(label) between 3 and 80),
  sort smallint not null default 0,
  is_active boolean not null default true
);
alter table public.moderation_reasons enable row level security;
revoke all on public.moderation_reasons from public, anon, authenticated;

insert into public.moderation_reasons (code, kind, label, sort) values
  ('fake_photo', 'reject', 'Photos are not of the real item', 1),
  ('copied_photo', 'reject', 'Photos copied from another listing or website', 2),
  ('prohibited_item', 'reject', 'Item is not allowed on YOUcart', 3),
  ('scam_price', 'reject', 'Price looks like a scam', 4),
  ('counterfeit_or_stolen', 'reject', 'Looks counterfeit or stolen', 5),
  ('proof_missing', 'reject', 'Proof of ownership was not given in time', 6),
  ('other_reject', 'reject', 'Other reason (explained below)', 9),
  ('photos_unclear', 'changes', 'Photos are unclear or do not show the item', 1),
  ('title_mismatch', 'changes', 'Title does not match the photos', 2),
  ('wrong_category', 'changes', 'Wrong category', 3),
  ('price_unrealistic', 'changes', 'Price looks unrealistic', 4),
  ('missing_details', 'changes', 'Missing details buyers need', 5),
  ('contact_in_text', 'changes', 'Phone numbers or contact details in the text', 6),
  ('other_changes', 'changes', 'Other change needed (explained below)', 9);

create function public.moderation_reason_list() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('code', r.code, 'kind', r.kind, 'label', r.label) order by r.kind, r.sort), '[]'::jsonb)
    from public.moderation_reasons r where r.is_active;
$$;

-- ---------------------------------------------------------------------------
-- 2. New columns
-- ---------------------------------------------------------------------------
alter table public.listings
  add column review_kind text check (review_kind in ('rejected', 'changes_requested')),
  add column moderation_reason_code text references public.moderation_reasons (code),
  add column review_path text not null default 'staff' check (review_path in ('staff', 'auto_trusted'));

alter table public.profiles
  add column always_review boolean not null default false;

-- ---------------------------------------------------------------------------
-- 3. Records: reviews, proof requests, contact checks, risk events
-- ---------------------------------------------------------------------------
create table public.listing_reviews (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings (id) on delete cascade,
  reviewer_id uuid references public.profiles (id) on delete set null,   -- empty = approved automatically
  decision text not null check (decision in ('approved', 'changes_requested', 'rejected')),
  reason_code text references public.moderation_reasons (code),
  note text check (note is null or char_length(note) <= 500),
  checklist jsonb not null default '{}'::jsonb,
  automatic boolean not null default false,
  second_review text not null default 'not_needed' check (second_review in ('not_needed', 'needed', 'confirmed', 'overturned')),
  second_reviewer uuid references public.profiles (id) on delete set null,
  second_note text check (second_note is null or char_length(second_note) <= 500),
  second_at timestamptz,
  audit_result text check (audit_result in ('ok', 'wrong')),
  audited_by uuid references public.profiles (id) on delete set null,
  audit_note text check (audit_note is null or char_length(audit_note) <= 500),
  audited_at timestamptz,
  created_at timestamptz not null default now()
);
create index listing_reviews_listing_idx on public.listing_reviews (listing_id, created_at desc);
create index listing_reviews_reviewer_idx on public.listing_reviews (reviewer_id);
create index listing_reviews_second_idx on public.listing_reviews (created_at) where second_review = 'needed';
create index listing_reviews_audit_idx on public.listing_reviews (created_at) where decision = 'approved' and audit_result is null;
alter table public.listing_reviews enable row level security;
revoke all on public.listing_reviews from public, anon, authenticated;

create table public.listing_proof_requests (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings (id) on delete cascade,
  requested_by uuid references public.profiles (id) on delete set null,
  kind text not null check (kind in ('dated_note_photo', 'serial_or_imei', 'receipt_or_invoice')),
  instructions text check (instructions is null or char_length(instructions) <= 300),
  status text not null default 'open' check (status in ('open', 'submitted', 'accepted', 'refused', 'expired')),
  seller_reply text check (seller_reply is null or char_length(seller_reply) between 3 and 300),
  replied_at timestamptz,
  decided_by uuid references public.profiles (id) on delete set null,
  decided_at timestamptz,
  decision_note text check (decision_note is null or char_length(decision_note) <= 300),
  expires_at timestamptz not null,
  created_at timestamptz not null default now()
);
create unique index listing_proof_one_live on public.listing_proof_requests (listing_id) where status in ('open', 'submitted');
create index listing_proof_requested_by_idx on public.listing_proof_requests (requested_by);
alter table public.listing_proof_requests enable row level security;
revoke all on public.listing_proof_requests from public, anon, authenticated;

create table public.listing_contact_checks (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings (id) on delete cascade,
  checked_by uuid references public.profiles (id) on delete set null,
  method text not null check (method in ('call', 'message')),
  outcome text not null check (outcome in ('confirmed', 'not_confirmed', 'no_answer', 'declined')),
  note text check (note is null or char_length(note) <= 300),
  created_at timestamptz not null default now()
);
create index listing_contact_checks_listing_idx on public.listing_contact_checks (listing_id, created_at desc);
create index listing_contact_checks_by_idx on public.listing_contact_checks (checked_by);
alter table public.listing_contact_checks enable row level security;
revoke all on public.listing_contact_checks from public, anon, authenticated;

create table public.seller_risk_events (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles (id) on delete cascade,
  kind text not null check (kind in ('report_actioned', 'not_as_described', 'fake_item', 'not_delivered')),
  ref_type text not null check (ref_type in ('report', 'dispute')),
  ref_id uuid not null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  unique (ref_type, ref_id, kind)
);
create index seller_risk_events_seller_idx on public.seller_risk_events (seller_id, created_at desc);
create index seller_risk_events_by_idx on public.seller_risk_events (created_by);
alter table public.seller_risk_events enable row level security;
revoke all on public.seller_risk_events from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Trust
-- ---------------------------------------------------------------------------
create function public.seller_recent_problems(p_seller uuid) returns integer
language sql stable security definer set search_path = ''
as $$
  select count(*)::integer from public.seller_risk_events e
   where e.seller_id = p_seller and e.created_at > now() - interval '90 days';
$$;

create function public.seller_is_trusted(p_seller uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select p.verification_level = 'identity_verified'
     and p.account_state = 'active'
     and not p.always_review
     and public.seller_recent_problems(p.id) = 0
     and (select count(*) from public.orders o where o.seller_id = p.id and o.status = 'completed')
           >= public.setting_numeric('moderation.trusted_min_sales', 5)
    from public.profiles p where p.id = p_seller;
$$;

create function public.promotion_hold_reason(p_seller uuid) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  need integer := public.setting_numeric('promotion.min_sales', 3)::integer;
  done integer;
  flagged boolean;
begin
  select count(*)::integer into done from public.orders o where o.seller_id = p_seller and o.status = 'completed';
  select p.always_review into flagged from public.profiles p where p.id = p_seller;
  if coalesce(flagged, false) then
    return 'Promotion is paused while we re-check your listings.';
  end if;
  if need > 0 and done < need then
    return 'Promotion opens after ' || need || ' completed sales. You have ' || done || '.';
  end if;
  return null;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. The review rules (listings_before_write) and the automatic-approval record
-- ---------------------------------------------------------------------------
create or replace function public.listings_before_write()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  seller public.profiles;
  cat public.categories;
  rec record;
  needs_review boolean := false;
  publishing boolean := false;
  content_changed boolean := true;
  high_value numeric := public.setting_numeric('moderation.high_value_zmw', 10000);
  new_seller_days numeric := public.setting_numeric('moderation.new_seller_days', 30);
  review_all boolean := public.setting_bool('moderation.review_every_listing', true);
  trusted_skip boolean := public.setting_bool('moderation.trusted_skip_review', false);
begin
  if tg_op = 'INSERT' then
    publishing := new.status = 'active';
  else
    publishing := new.status = 'active' and old.status is distinct from 'active';
    content_changed := (new.title, new.description, new.price_zmw, new.category_id)
                       is distinct from (old.title, old.description, old.price_zmw, old.category_id);
    if new.status = 'sold' and old.status is distinct from 'sold' then
      new.sold_at := now();
    end if;
    if not publishing and not content_changed then
      return new;
    end if;
  end if;

  select * into seller from public.profiles where id = new.seller_id;
  select * into cat from public.categories where id = new.category_id;

  if not cat.is_active then
    raise exception 'That category is not open yet.' using errcode = 'check_violation';
  end if;

  if publishing then
    if seller.account_state <> 'active' then
      raise exception 'Your account cannot publish listings right now.' using errcode = 'insufficient_privilege';
    end if;
    if public.setting_bool('listing.require_contact_verification', false)
       and seller.verification_level = 'unverified' then
      raise exception 'Verify your phone and email before publishing.' using errcode = 'insufficient_privilege';
    end if;
    if tg_op = 'INSERT' or not exists (select 1 from public.listing_images where listing_id = new.id) then
      raise exception 'Add at least one photo before publishing.' using errcode = 'check_violation';
    end if;
  end if;

  for rec in select t.term, t.action from public.prohibited_terms t where t.is_active loop
    if position(lower(rec.term) in lower(new.title || ' ' || coalesce(new.description, ''))) > 0 then
      if rec.action = 'block' then
        raise exception 'This listing looks like it breaks the prohibited items policy.'
          using errcode = 'check_violation';
      end if;
      needs_review := true;
    end if;
  end loop;

  needs_review := needs_review or cat.requires_review;

  -- Rules that always send a listing to a person, whoever the seller is.
  if new.price_zmw >= high_value then
    needs_review := true;
  end if;
  if seller.always_review then
    needs_review := true;
  end if;
  -- A listing a moderator turned down goes back to a person if it is edited or republished.
  if tg_op = 'UPDATE' and old.moderation_status = 'rejected' then
    needs_review := true;
  end if;
  -- A photo that is the same file as one on another listing.
  if tg_op = 'UPDATE' and exists (
    select 1 from public.listing_image_flags f where f.listing_id = new.id and f.status <> 'dismissed'
  ) then
    needs_review := true;
  end if;

  -- Every new or edited listing waits for a moderator unless staff have switched this off.
  -- A draft is not submitted yet: only the rules above apply to it. Publishing re-runs this and the switch then applies.
  -- Optional lighter touch: a trusted seller's plain listing is approved at once and joins the weekly audit sample.
  new.review_path := 'staff';
  if not needs_review and review_all and new.status <> 'draft' then
    if trusted_skip and public.seller_is_trusted(new.seller_id) then
      new.review_path := 'auto_trusted';
    else
      needs_review := true;
    end if;
  end if;

  if needs_review then
    new.moderation_status := 'pending'::public.moderation_status;
    new.review_kind := null;
    new.moderation_reason_code := null;
  else
    new.moderation_status := 'approved'::public.moderation_status;
    new.review_kind := null;
    new.moderation_reason_code := null;
  end if;
  return new;
end;
$$;



create function public.listings_after_auto_approve() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.review_path = 'auto_trusted' and new.moderation_status = 'approved'
     and (tg_op = 'INSERT' or old.moderation_status is distinct from 'approved' or old.review_path is distinct from 'auto_trusted') then
    insert into public.listing_reviews (listing_id, reviewer_id, decision, note, automatic)
    values (new.id, null, 'approved', 'Approved automatically: trusted seller.', true);
  end if;
  return new;
end;
$$;
create trigger listings_auto_approve_record after insert or update on public.listings
  for each row execute function public.listings_after_auto_approve();
revoke execute on function public.listings_after_auto_approve() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Reviewing: approve / needs changes / turn down
-- ---------------------------------------------------------------------------
create function public.review_listing(
  p_listing uuid, p_decision text, p_reason text default null, p_note text default null, p_checklist jsonb default '{}'::jsonb
) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  l public.listings;
  r public.moderation_reasons;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
  full_note text;
  lvl public.verification_level;
  review_id uuid;
  k text;
  title_text text;
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_decision not in ('approved', 'changes_requested', 'rejected') then
    raise exception 'Choose approve, needs changes or turn down.' using errcode = 'check_violation';
  end if;
  select * into l from public.listings where id = p_listing for update;
  if not found then
    raise exception 'Listing not found.' using errcode = 'no_data_found';
  end if;
  if l.seller_id = uid then
    raise exception 'You cannot review your own listing.' using errcode = 'insufficient_privilege';
  end if;
  if l.status <> 'active' or l.moderation_status <> 'pending' then
    raise exception 'This listing is not waiting for review.' using errcode = 'check_violation';
  end if;
  select p.verification_level into lvl from public.profiles p where p.id = l.seller_id;

  if p_decision = 'approved' then
    foreach k in array array['photos_real', 'title_matches', 'price_realistic', 'category_right'] loop
      if (p_checklist -> k) is distinct from 'true'::jsonb then
        raise exception 'Tick every check before approving, or ask for changes instead.' using errcode = 'check_violation';
      end if;
    end loop;
    if exists (select 1 from public.listing_proof_requests q where q.listing_id = l.id and q.status in ('open', 'submitted')) then
      raise exception 'Proof of ownership has been asked for. Decide on it first.' using errcode = 'check_violation';
    end if;
    if exists (select 1 from public.listing_image_flags f where f.listing_id = l.id and f.status = 'open')
       and (note is null or char_length(note) < 10) then
      raise exception 'A photo matches another listing. Write what you checked (at least 10 letters) before approving.' using errcode = 'check_violation';
    end if;
    update public.listing_image_flags set status = 'dismissed', reviewed_by = uid, reviewed_at = now(), note = note
     where listing_id = l.id and status = 'open';
    update public.listings
       set moderation_status = 'approved', review_kind = null, moderation_reason_code = null, moderation_note = note
     where id = l.id;
    full_note := note;
  else
    select * into r from public.moderation_reasons x
     where x.code = p_reason and x.is_active and x.kind = case when p_decision = 'rejected' then 'reject' else 'changes' end;
    if not found then
      raise exception 'Choose a reason from the list.' using errcode = 'check_violation';
    end if;
    if r.code like 'other%' and (note is null or char_length(note) < 10) then
      raise exception 'Explain in a few words (at least 10 letters).' using errcode = 'check_violation';
    end if;
    full_note := left(r.label || case when note is not null then ': ' || note else '' end, 500);
    update public.listings
       set moderation_status = 'rejected', review_kind = p_decision, moderation_reason_code = r.code, moderation_note = full_note
     where id = l.id;
    if r.code = 'copied_photo' then
      update public.listing_image_flags set status = 'confirmed', reviewed_by = uid, reviewed_at = now()
       where listing_id = l.id and status = 'open';
    end if;
  end if;

  insert into public.listing_reviews (listing_id, reviewer_id, decision, reason_code, note, checklist, second_review)
  values (l.id, uid, p_decision, case when p_decision = 'approved' then null else p_reason end, note,
          coalesce(p_checklist, '{}'::jsonb),
          case when p_decision = 'rejected' and lvl = 'identity_verified' then 'needed' else 'not_needed' end)
  returning id into review_id;

  title_text := case p_decision when 'approved' then 'Your listing is live'
                                when 'changes_requested' then 'Changes needed on your listing'
                                else 'Your listing was turned down' end;
  perform public.notify(l.seller_id, 'listings', 'listing.reviewed', title_text,
    left(l.title || coalesce(' - ' || full_note, ''), 300), '/selling/listing/' || l.id, 'review:' || review_id);

  perform public.write_audit('listing.reviewed', 'listing', l.id::text,
    jsonb_build_object('decision', p_decision, 'reason', p_reason, 'review', review_id));
end;
$$;

-- The seller answers a "needs changes" and puts the listing back in the queue.
create function public.listing_resubmit(p_listing uuid, p_message text default null) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  l public.listings;
  msg text := left(nullif(btrim(coalesce(p_message, '')), ''), 300);
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  select * into l from public.listings where id = p_listing for update;
  if not found or l.seller_id <> uid then
    raise exception 'That listing was not found.' using errcode = 'no_data_found';
  end if;
  if l.status <> 'active' or l.moderation_status <> 'rejected' or l.review_kind is distinct from 'changes_requested' then
    raise exception 'This listing is not waiting for your changes.' using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.listing_proof_requests q where q.listing_id = l.id and q.status = 'open') then
    raise exception 'Answer the proof request first.' using errcode = 'check_violation';
  end if;
  update public.listings
     set moderation_status = 'pending', review_kind = null, moderation_reason_code = null,
         moderation_note = case when msg is null then null else 'Seller says: ' || msg end
   where id = l.id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 7. Second review of turned-down listings from ID-verified sellers, and the audit sample
-- ---------------------------------------------------------------------------
create function public.listing_photos_json(p_listing uuid) returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(i.storage_path order by i.position), '[]'::jsonb)
    from public.listing_images i where i.listing_id = p_listing;
$$;

create function public.second_review_queue() returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare uid uuid := (select auth.uid());
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'review_id', r.id, 'listing_id', l.id, 'title', l.title, 'price', l.price_zmw,
      'seller', p.display_name, 'reason', m.label, 'note', r.note,
      'decided_at', r.created_at, 'photos', public.listing_photos_json(l.id)) order by r.created_at)
    from public.listing_reviews r
    join public.listings l on l.id = r.listing_id
    join public.profiles p on p.id = l.seller_id
    left join public.moderation_reasons m on m.code = r.reason_code
    where r.second_review = 'needed' and r.reviewer_id is distinct from uid
  ), '[]'::jsonb);
end;
$$;

create function public.second_review_decide(p_review uuid, p_agree boolean, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  r public.listing_reviews;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if note is null or char_length(note) < 5 then
    raise exception 'Write a short note.' using errcode = 'check_violation';
  end if;
  select * into r from public.listing_reviews where id = p_review for update;
  if not found or r.second_review <> 'needed' then
    raise exception 'That review is not waiting for a second look.' using errcode = 'no_data_found';
  end if;
  if r.reviewer_id = uid then
    raise exception 'A different moderator must do the second review.' using errcode = 'insufficient_privilege';
  end if;
  update public.listing_reviews
     set second_review = case when p_agree then 'confirmed' else 'overturned' end,
         second_reviewer = uid, second_note = note, second_at = now()
   where id = r.id;
  if not p_agree then
    update public.listings
       set moderation_status = 'pending', review_kind = null, moderation_reason_code = null, moderation_note = null
     where id = r.listing_id and status = 'active' and moderation_status = 'rejected';
  end if;
  perform public.write_audit('listing.second_review', 'listing', r.listing_id::text,
    jsonb_build_object('review', r.id, 'agree', p_agree));
end;
$$;

create function public.audit_sample(p_limit integer default 10) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare uid uuid := (select auth.uid());
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(x.j) from (
      select jsonb_build_object(
        'review_id', r.id, 'listing_id', l.id, 'title', l.title, 'price', l.price_zmw,
        'seller', p.display_name, 'automatic', r.automatic, 'decided_at', r.created_at,
        'photos', public.listing_photos_json(l.id)) as j
      from public.listing_reviews r
      join public.listings l on l.id = r.listing_id
      join public.profiles p on p.id = l.seller_id
      where r.decision = 'approved' and r.audit_result is null
        and r.created_at > now() - interval '14 days'
        and r.reviewer_id is distinct from uid
        and l.status = 'active' and l.moderation_status = 'approved'
      order by random()
      limit least(greatest(coalesce(p_limit, 10), 1), 30)
    ) x
  ), '[]'::jsonb);
end;
$$;

create function public.audit_decide(p_review uuid, p_ok boolean, p_note text default null) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  r public.listing_reviews;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if not p_ok and (note is null or char_length(note) < 5) then
    raise exception 'Say what was wrong (a few words).' using errcode = 'check_violation';
  end if;
  select * into r from public.listing_reviews where id = p_review for update;
  if not found or r.decision <> 'approved' or r.audit_result is not null then
    raise exception 'That approval is not in the audit sample.' using errcode = 'no_data_found';
  end if;
  if r.reviewer_id = uid then
    raise exception 'You cannot audit your own approval.' using errcode = 'insufficient_privilege';
  end if;
  update public.listing_reviews
     set audit_result = case when p_ok then 'ok' else 'wrong' end, audited_by = uid, audit_note = note, audited_at = now()
   where id = r.id;
  if not p_ok then
    update public.listings
       set moderation_status = 'pending', review_kind = null, moderation_reason_code = null, moderation_note = null
     where id = r.listing_id and status = 'active' and moderation_status = 'approved';
  end if;
  perform public.write_audit('listing.audited', 'listing', r.listing_id::text,
    jsonb_build_object('review', r.id, 'ok', p_ok));
end;
$$;

-- ---------------------------------------------------------------------------
-- 8. Proof of ownership
-- ---------------------------------------------------------------------------
create function public.proof_expire_old() returns void
language sql security definer set search_path = ''
as $$
  update public.listing_proof_requests set status = 'expired' where status = 'open' and expires_at < now();
$$;

create function public.proof_request(p_listing uuid, p_kind text, p_instructions text default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  l public.listings;
  new_id uuid;
  instructions text := left(nullif(btrim(coalesce(p_instructions, '')), ''), 300);
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('dated_note_photo', 'serial_or_imei', 'receipt_or_invoice') then
    raise exception 'Choose what the seller should show.' using errcode = 'check_violation';
  end if;
  perform public.proof_expire_old();
  select * into l from public.listings where id = p_listing for update;
  if not found then
    raise exception 'Listing not found.' using errcode = 'no_data_found';
  end if;
  if l.seller_id = uid then
    raise exception 'You cannot ask for proof on your own listing.' using errcode = 'insufficient_privilege';
  end if;
  if l.status <> 'active' or l.moderation_status <> 'pending' then
    raise exception 'Proof can only be asked for while a listing is waiting for review.' using errcode = 'check_violation';
  end if;
  begin
    insert into public.listing_proof_requests (listing_id, requested_by, kind, instructions, expires_at)
    values (l.id, uid, p_kind, instructions,
            now() + make_interval(days => public.setting_numeric('moderation.proof_days', 7)::integer))
    returning id into new_id;
  exception when unique_violation then
    raise exception 'Proof has already been asked for on this listing.' using errcode = 'check_violation';
  end;
  perform public.notify(l.seller_id, 'listings', 'listing.proof_requested', 'Please show proof for your listing',
    left(l.title, 200), '/selling/listing/' || l.id, 'proof:' || new_id);
  perform public.write_audit('listing.proof_requested', 'listing', l.id::text, jsonb_build_object('kind', p_kind, 'request', new_id));
  return new_id;
end;
$$;

-- What the seller sees on their own listing.
create function public.proof_my(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  q public.listing_proof_requests;
begin
  if uid is null or not exists (select 1 from public.listings l where l.id = p_listing and l.seller_id = uid) then
    return null;
  end if;
  perform public.proof_expire_old();
  select * into q from public.listing_proof_requests where listing_id = p_listing order by created_at desc limit 1;
  if not found then
    return null;
  end if;
  return jsonb_build_object('id', q.id, 'kind', q.kind, 'instructions', q.instructions, 'status', q.status,
    'reply', q.seller_reply, 'expires_at', q.expires_at, 'decision_note', q.decision_note);
end;
$$;

create function public.proof_submit(p_request uuid, p_reply text) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  q public.listing_proof_requests;
  reply text := left(nullif(btrim(coalesce(p_reply, '')), ''), 300);
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if reply is null or char_length(reply) < 3 then
    raise exception 'Write your answer (at least 3 letters).' using errcode = 'check_violation';
  end if;
  perform public.proof_expire_old();
  select * into q from public.listing_proof_requests where id = p_request for update;
  if not found or not exists (select 1 from public.listings l where l.id = q.listing_id and l.seller_id = uid) then
    raise exception 'That request was not found.' using errcode = 'no_data_found';
  end if;
  if q.status <> 'open' then
    raise exception 'This request is closed.' using errcode = 'check_violation';
  end if;
  update public.listing_proof_requests set status = 'submitted', seller_reply = reply, replied_at = now() where id = q.id;
end;
$$;

create function public.proof_decide(p_request uuid, p_accept boolean, p_note text default null) returns void
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  q public.listing_proof_requests;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into q from public.listing_proof_requests where id = p_request for update;
  if not found or q.status <> 'submitted' then
    raise exception 'There is no answer waiting for a decision.' using errcode = 'no_data_found';
  end if;
  if not p_accept and note is null then
    raise exception 'Say why the proof was not enough.' using errcode = 'check_violation';
  end if;
  update public.listing_proof_requests
     set status = case when p_accept then 'accepted' else 'refused' end, decided_by = uid, decided_at = now(), decision_note = note
   where id = q.id;
  perform public.write_audit('listing.proof_decided', 'listing', q.listing_id::text,
    jsonb_build_object('request', q.id, 'accepted', p_accept));
end;
$$;

-- ---------------------------------------------------------------------------
-- 9. Call or message check on a listing
-- ---------------------------------------------------------------------------
create function public.listing_check_number(p_listing uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare phone text;
begin
  if not (public.has_staff_role('moderator') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select c.phone into phone from public.profile_contacts c
    join public.listings l on l.seller_id = c.user_id where l.id = p_listing;
  -- Looking at a private number is always recorded.
  perform public.write_audit('listing.contact_viewed', 'listing', p_listing::text, '{}'::jsonb);
  return phone;
end;
$$;

create function public.listing_check_record(p_listing uuid, p_method text, p_outcome text, p_note text default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  new_id uuid;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
begin
  if not (public.has_staff_role('moderator') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_method not in ('call', 'message') or p_outcome not in ('confirmed', 'not_confirmed', 'no_answer', 'declined') then
    raise exception 'Choose how you checked and what happened.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.listings l where l.id = p_listing) then
    raise exception 'Listing not found.' using errcode = 'no_data_found';
  end if;
  insert into public.listing_contact_checks (listing_id, checked_by, method, outcome, note)
  values (p_listing, uid, p_method, p_outcome, note) returning id into new_id;
  perform public.write_audit('listing.contact_checked', 'listing', p_listing::text,
    jsonb_build_object('method', p_method, 'outcome', p_outcome));
  return new_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- 10. Seller risk: confirmed problems tighten the checks
-- ---------------------------------------------------------------------------
create function public.seller_risk_after_insert() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if public.seller_recent_problems(new.seller_id) >= public.setting_numeric('moderation.risk_threshold', 2)
     and not (select p.always_review from public.profiles p where p.id = new.seller_id) then
    update public.profiles set always_review = true where id = new.seller_id;
    -- Their live listings go back to a person.
    update public.listings
       set moderation_status = 'pending', review_kind = null, moderation_reason_code = null, moderation_note = null
     where seller_id = new.seller_id and status = 'active' and moderation_status = 'approved';
    perform public.notify(new.seller_id, 'listings', 'listing.recheck', 'We are re-checking your listings',
      'After problems reported on your account, your listings are being checked again. They may be hidden until then.',
      '/selling/listings', 'recheck:' || new.id);
  end if;
  return new;
end;
$$;
create trigger seller_risk_after_insert after insert on public.seller_risk_events
  for each row execute function public.seller_risk_after_insert();
revoke execute on function public.seller_risk_after_insert() from public, anon, authenticated;

-- A report staff confirmed (actioned) about a seller-fault reason counts as a problem.
create or replace function public.resolve_report(p_report_id uuid, p_status public.report_status, p_note text default null)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  rep public.reports;
  who uuid;
begin
  if not (public.has_staff_role('moderator') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;

  update public.reports
     set status = p_status, decision_note = left(p_note, 500),
         reviewed_by = (select auth.uid()), reviewed_at = now()
   where id = p_report_id
   returning * into rep;
  if not found then
    raise exception 'Report not found.' using errcode = 'no_data_found';
  end if;

  if p_status = 'actioned' and rep.reason in ('scam_or_fake', 'counterfeit_or_stolen', 'wrong_details', 'prohibited_item') then
    who := case rep.target_type
             when 'listing' then (select l.seller_id from public.listings l where l.id = rep.target_id)
             when 'user' then rep.target_id
             else null end;
    if who is not null and exists (select 1 from public.profiles p where p.id = who) then
      insert into public.seller_risk_events (seller_id, kind, ref_type, ref_id, created_by)
      values (who, 'report_actioned', 'report', rep.id, (select auth.uid()))
      on conflict do nothing;
    end if;
  end if;

  perform public.write_audit('report.resolved', 'report', p_report_id::text,
    jsonb_build_object('status', p_status, 'note', p_note));
end;
$$;

-- Support marks that the seller was at fault in a dispute.
create function public.dispute_seller_fault(p_dispute uuid, p_kind text) returns void
language plpgsql security definer set search_path = ''
as $$
declare seller uuid;
begin
  if not public.has_staff_role('support') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('not_as_described', 'fake_item', 'not_delivered') then
    raise exception 'Choose what the seller did wrong.' using errcode = 'check_violation';
  end if;
  select o.seller_id into seller from public.disputes d join public.orders o on o.id = d.order_id where d.id = p_dispute;
  if seller is null then
    raise exception 'Dispute not found.' using errcode = 'no_data_found';
  end if;
  insert into public.seller_risk_events (seller_id, kind, ref_type, ref_id, created_by)
  values (seller, p_kind, 'dispute', p_dispute, (select auth.uid()))
  on conflict do nothing;
  perform public.write_audit('dispute.seller_fault', 'dispute', p_dispute::text, jsonb_build_object('kind', p_kind));
end;
$$;

create function public.seller_clear_review_flag(p_seller uuid, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('moderator') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_note is null or char_length(btrim(p_note)) < 5 then
    raise exception 'Write why the extra checks can stop.' using errcode = 'check_violation';
  end if;
  update public.profiles set always_review = false where id = p_seller;
  perform public.write_audit('seller.review_flag_cleared', 'user', p_seller::text, jsonb_build_object('note', left(p_note, 300)));
end;
$$;

-- ---------------------------------------------------------------------------
-- 11. Everything a moderator needs on the review card, in one call
-- ---------------------------------------------------------------------------
create function public.listing_review_context(p_listing uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  l public.listings;
  p public.profiles;
begin
  if not (public.has_staff_role('moderator') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into l from public.listings where id = p_listing;
  if not found then
    raise exception 'Listing not found.' using errcode = 'no_data_found';
  end if;
  select * into p from public.profiles where id = l.seller_id;
  perform public.proof_expire_old();
  return jsonb_build_object(
    'seller_level', p.verification_level,
    'seller_since', p.created_at,
    'completed_sales', (select count(*) from public.orders o where o.seller_id = p.id and o.status = 'completed'),
    'recent_problems', public.seller_recent_problems(p.id),
    'always_review', p.always_review,
    'trusted', public.seller_is_trusted(p.id),
    'matching_photos', coalesce((
      select jsonb_agg(jsonb_build_object('other_listing', f.other_listing_id, 'other_title', o.title, 'other_seller', op.display_name, 'status', f.status))
        from public.listing_image_flags f
        join public.listings o on o.id = f.other_listing_id
        join public.profiles op on op.id = o.seller_id
       where f.listing_id = l.id), '[]'::jsonb),
    'checks', coalesce((
      select jsonb_agg(jsonb_build_object('method', c.method, 'outcome', c.outcome, 'note', c.note, 'at', c.created_at) order by c.created_at desc)
        from (select * from public.listing_contact_checks x where x.listing_id = l.id order by x.created_at desc limit 5) c), '[]'::jsonb),
    'proof', (select jsonb_build_object('id', q.id, 'kind', q.kind, 'instructions', q.instructions, 'status', q.status,
                'reply', q.seller_reply, 'expires_at', q.expires_at)
                from public.listing_proof_requests q where q.listing_id = l.id order by q.created_at desc limit 1),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('decision', r.decision, 'reason', m.label, 'note', r.note, 'at', r.created_at) order by r.created_at desc)
        from (select * from public.listing_reviews y where y.listing_id = l.id order by y.created_at desc limit 5) r
        left join public.moderation_reasons m on m.code = r.reason_code), '[]'::jsonb)
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Promotion hold
-- ---------------------------------------------------------------------------
create or replace function public.promotion_request(p_listing uuid, p_days integer) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  l public.listings;
  price numeric;
  new_id uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('promotion.enabled') then
    raise exception 'Promotion is not available yet.' using errcode = 'check_violation';
  end if;
  select * into l from public.listings where id = p_listing;
  if not found or not public.promotion_can_manage(l) then
    raise exception 'That listing was not found.' using errcode = 'no_data_found';
  end if;
  if p_days not in (7, 14, 30) then
    raise exception 'Choose 7, 14 or 30 days.' using errcode = 'check_violation';
  end if;
  if public.promotion_hold_reason(l.seller_id) is not null then
    raise exception '%', public.promotion_hold_reason(l.seller_id) using errcode = 'check_violation';
  end if;
  if l.status <> 'active' or l.moderation_status <> 'approved' then
    raise exception 'Only an active listing that has been approved can be promoted.' using errcode = 'check_violation';
  end if;
  if (select count(*) from public.promotion_requests r where r.requested_by = uid and r.status = 'requested')
       >= public.setting_numeric('promotion.max_open_requests', 3) then
    raise exception 'You already have the most promotion requests waiting. Wait for a decision first.' using errcode = 'check_violation';
  end if;
  price := (public.promotion_prices() ->> case p_days when 7 then 'd7' when 14 then 'd14' else 'd30' end)::numeric;
  begin
    insert into public.promotion_requests (listing_id, requested_by, days, price_zmw) values (l.id, uid, p_days, price) returning id into new_id;
  exception when unique_violation then
    raise exception 'This listing already has a promotion request waiting.' using errcode = 'check_violation';
  end;
  return new_id;
end;
$$;

create or replace function public.promotion_decide(p_request uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  r public.promotion_requests;
  l public.listings;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
  start_from timestamptz;
begin
  if not public.promotion_staff_can() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into r from public.promotion_requests where id = p_request for update;
  if not found or r.status <> 'requested' then
    raise exception 'No waiting request with that id.' using errcode = 'no_data_found';
  end if;
  if r.requested_by = uid then
    raise exception 'You cannot decide your own request.' using errcode = 'insufficient_privilege';
  end if;

  if p_approve and public.promotion_hold_reason(r.requested_by) is not null then
    raise exception '%', public.promotion_hold_reason(r.requested_by) using errcode = 'check_violation';
  end if;

  if p_approve then
    if note is null or char_length(note) < 3 then
      raise exception 'Type the payment reference before approving.' using errcode = 'check_violation';
    end if;
    select * into l from public.listings where id = r.listing_id;
    if l.status <> 'active' or l.moderation_status <> 'approved' then
      raise exception 'The listing is no longer active and approved. Reject this request and refund the seller.' using errcode = 'check_violation';
    end if;
    select greatest(now(), coalesce((select p.ends_at from public.promoted_listings p where p.listing_id = r.listing_id), now())) into start_from;
    insert into public.promoted_listings (listing_id, starts_at, ends_at, last_request)
    values (r.listing_id, now(), start_from + make_interval(days => r.days), r.id)
    on conflict (listing_id) do update set ends_at = excluded.ends_at, last_request = excluded.last_request;
    update public.promotion_requests
       set status = 'approved', payment_reference = note, decided_by = uid, decided_at = now() where id = r.id;
    perform public.notify(r.requested_by, 'listings', 'promotion_approved', 'Your listing is promoted',
      'Your listing is promoted for ' || r.days || ' days.', '/listing/' || r.listing_id, 'promotion_approved:' || r.id);
  else
    if note is null then
      raise exception 'Say why the request is rejected.' using errcode = 'check_violation';
    end if;
    update public.promotion_requests
       set status = 'rejected', decision_note = note, decided_by = uid, decided_at = now() where id = r.id;
    perform public.notify(r.requested_by, 'listings', 'promotion_rejected', 'Promotion request not approved',
      left(note, 200), '/listing/' || r.listing_id, 'promotion_rejected:' || r.id);
  end if;
  perform public.write_audit(case when p_approve then 'promotion.approved' else 'promotion.rejected' end, 'listing', r.listing_id::text,
    jsonb_build_object('request', r.id, 'days', r.days, 'price_zmw', r.price_zmw, 'note', note));
end;
$$;

-- ---------------------------------------------------------------------------
-- 12. Who may call what
-- ---------------------------------------------------------------------------
revoke execute on function
  public.moderation_reason_list(), public.seller_recent_problems(uuid), public.seller_is_trusted(uuid), public.promotion_hold_reason(uuid),
  public.review_listing(uuid, text, text, text, jsonb), public.listing_resubmit(uuid, text), public.listing_photos_json(uuid),
  public.second_review_queue(), public.second_review_decide(uuid, boolean, text), public.audit_sample(integer), public.audit_decide(uuid, boolean, text),
  public.proof_expire_old(), public.proof_request(uuid, text, text), public.proof_my(uuid), public.proof_submit(uuid, text), public.proof_decide(uuid, boolean, text),
  public.listing_check_number(uuid), public.listing_check_record(uuid, text, text, text),
  public.dispute_seller_fault(uuid, text), public.seller_clear_review_flag(uuid, text), public.listing_review_context(uuid)
  from public, anon, authenticated;
grant execute on function
  public.moderation_reason_list(),
  public.review_listing(uuid, text, text, text, jsonb), public.listing_resubmit(uuid, text),
  public.second_review_queue(), public.second_review_decide(uuid, boolean, text), public.audit_sample(integer), public.audit_decide(uuid, boolean, text),
  public.proof_request(uuid, text, text), public.proof_my(uuid), public.proof_submit(uuid, text), public.proof_decide(uuid, boolean, text),
  public.listing_check_number(uuid), public.listing_check_record(uuid, text, text, text),
  public.dispute_seller_fault(uuid, text), public.seller_clear_review_flag(uuid, text), public.listing_review_context(uuid)
  to authenticated;
-- Helpers used only inside other functions (not callable from the app): seller_recent_problems, seller_is_trusted,
-- promotion_hold_reason, listing_photos_json, proof_expire_old.
