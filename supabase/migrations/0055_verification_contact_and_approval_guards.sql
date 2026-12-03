-- Verification hardening, part 1: telephone contact, call records, officer checklist and approval guards.
--
-- Principles (see the directive this implements):
--   * A number typed into a form is NOT a verified number. Only an officer's recorded call can confirm it.
--   * An uploaded document is NOT an accepted document, and a recorded check that is failed or inconclusive is NOT a pass.
--   * The rules live in triggers on the application tables, so no function (new or old) can approve around them.
--   * Everything an officer records is permanent and audited. Numbers are private to verification staff.
--
-- Existing behaviour is kept: the decide functions still do their own friendly checks first; these guards are the
-- backstop that cannot be skipped. Existing approved sellers and businesses are not touched.

-- ---------------------------------------------------------------------------
-- 1. Telephone numbers
-- ---------------------------------------------------------------------------
-- Turns what a person typed into +260XXXXXXXXX, or null when it cannot be a Zambian number.
create function public.zm_phone_clean(p_value text)
returns text
language plpgsql immutable set search_path = ''
as $$
declare
  digits text := regexp_replace(coalesce(p_value, ''), '[\s\-().]', '', 'g');
begin
  if digits ~ '^\+260[0-9]{9}$' then return digits; end if;
  if digits ~ '^260[0-9]{9}$' then return '+' || digits; end if;
  if digits ~ '^0[0-9]{9}$' then return '+260' || substr(digits, 2); end if;
  return null;
end;
$$;

alter table public.seller_application_private
  add column if not exists preferred_contact text check (preferred_contact in ('call', 'sms', 'whatsapp', 'email'));
alter table public.business_application_private
  add column if not exists rep_phone text check (rep_phone ~ '^\+260[0-9]{9}$'),
  add column if not exists preferred_contact text check (preferred_contact in ('call', 'sms', 'whatsapp', 'email'));

-- ---------------------------------------------------------------------------
-- 2. Call records (permanent) and the seller checklist (permanent)
-- ---------------------------------------------------------------------------
create table public.verification_contact_checks (
  id uuid primary key default gen_random_uuid(),
  subject_type text not null check (subject_type in ('seller_application', 'business_application')),
  subject_id uuid not null,
  contact_role text not null check (contact_role in ('applicant', 'business', 'representative', 'director_or_owner')),
  number_contacted text not null check (number_contacted ~ '^\+260[0-9]{9}$'),
  outcome text not null check (outcome in (
    'call_attempted', 'call_answered', 'identity_confirmed', 'identity_not_confirmed',
    'unreachable', 'belongs_to_another', 'follow_up_required')),
  notes text not null check (char_length(btrim(notes)) between 5 and 1000),
  officer_id uuid not null references public.profiles (id),
  called_at timestamptz not null default clock_timestamp()
);
create index verification_contact_checks_subject_idx on public.verification_contact_checks (subject_type, subject_id, called_at desc);

create table public.seller_application_checks (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.seller_applications (id) on delete cascade,
  check_type text not null check (check_type in (
    'name_matches_id', 'photo_matches_selfie', 'id_number_consistent',
    'documents_genuine', 'address_proof_matches', 'address_proof_recent')),
  result text not null check (result in ('passed', 'failed', 'inconclusive')),
  notes text not null check (char_length(btrim(notes)) between 5 and 1000),
  checked_by uuid not null references public.profiles (id),
  checked_at timestamptz not null default clock_timestamp()
);
create index seller_application_checks_idx on public.seller_application_checks (application_id, check_type, checked_at desc);

-- Records cannot be edited. (Deleting a whole application removes its checklist with it.)
create function public.verification_record_immutable()
returns trigger
language plpgsql set search_path = ''
as $$
begin
  raise exception 'Verification records cannot be changed.' using errcode = 'insufficient_privilege';
end;
$$;
create trigger verification_contact_checks_no_edit before update on public.verification_contact_checks
  for each row execute function public.verification_record_immutable();
create trigger seller_application_checks_no_edit before update on public.seller_application_checks
  for each row execute function public.verification_record_immutable();

alter table public.verification_contact_checks enable row level security;
alter table public.seller_application_checks enable row level security;
revoke all on public.verification_contact_checks, public.seller_application_checks from anon, authenticated;

-- More kinds of business check: the officer's review of directors and owners, and proof the trader really trades.
alter table public.business_application_checks drop constraint if exists business_application_checks_check_type_check;
alter table public.business_application_checks add constraint business_application_checks_check_type_check
  check (check_type in ('registry_lookup', 'tpin_check', 'phone_call', 'video_call', 'address_check', 'authority_confirmed',
                        'permit_check', 'ownership_review', 'trading_activity', 'other'));

insert into public.platform_settings (key, value, note) values
  ('verification.address_proof_max_months', '3', 'Proof of address should be no older than this many months. The officer records whether it is recent enough.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Applicant: their own contact details
-- ---------------------------------------------------------------------------
-- The seller's number is kept in the private contact record (profile_contacts), never shown to other people.
create function public.seller_application_set_contact(p_phone text, p_preferred text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  a public.seller_applications;
  clean text := public.zm_phone_clean(p_phone);
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if clean is null or clean !~ '^\+260[79][0-9]{8}$' then
    raise exception 'Enter a Zambian mobile number, for example +260971234567.' using errcode = 'check_violation';
  end if;
  if p_preferred is null or p_preferred not in ('call', 'sms', 'whatsapp', 'email') then
    raise exception 'Choose how we should contact you.' using errcode = 'check_violation';
  end if;
  select * into a from public.seller_applications
   where user_id = uid and status in ('draft', 'additional_information_required') for update;
  if not found then
    raise exception 'Start your application first.' using errcode = 'no_data_found';
  end if;
  insert into public.profile_contacts (user_id, phone) values (uid, clean)
  on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  insert into public.seller_application_private (application_id, preferred_contact) values (a.id, p_preferred)
  on conflict (application_id) do update set preferred_contact = excluded.preferred_contact;
end;
$$;

create function public.business_application_set_contact(p_id uuid, p_business_phone text, p_rep_phone text, p_preferred text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  a public.business_applications := public.business_application_editable(p_id);
  biz text := public.zm_phone_clean(p_business_phone);
  rep text := public.zm_phone_clean(p_rep_phone);
begin
  if biz is null then
    raise exception 'Enter the business telephone number as +260XXXXXXXXX.' using errcode = 'check_violation';
  end if;
  if rep is null then
    raise exception 'Enter the representative''s own telephone number as +260XXXXXXXXX.' using errcode = 'check_violation';
  end if;
  if p_preferred is null or p_preferred not in ('call', 'sms', 'whatsapp', 'email') then
    raise exception 'Choose how we should contact you.' using errcode = 'check_violation';
  end if;
  update public.business_applications set phone = biz where id = a.id;
  insert into public.business_application_private (application_id, rep_phone, preferred_contact) values (a.id, rep, p_preferred)
  on conflict (application_id) do update set rep_phone = excluded.rep_phone, preferred_contact = excluded.preferred_contact;
end;
$$;

-- ---------------------------------------------------------------------------
-- 4. Officer: call records, checklist, and the private contact overview
-- ---------------------------------------------------------------------------
-- The number the officer must call for a role, read from the private records.
create function public.verification_number_for(p_type text, p_id uuid, p_role text)
returns text
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_type = 'seller_application' then
    if p_role <> 'applicant' then return null; end if;
    return (select c.phone from public.profile_contacts c
              join public.seller_applications a on a.user_id = c.user_id where a.id = p_id);
  end if;
  if p_role = 'business' then
    return public.zm_phone_clean((select a.phone from public.business_applications a where a.id = p_id));
  elsif p_role = 'representative' then
    return (select pv.rep_phone from public.business_application_private pv where pv.application_id = p_id);
  end if;
  return null;
end;
$$;

create function public.verification_record_contact(
  p_subject_type text, p_subject_id uuid, p_role text, p_outcome text, p_notes text, p_number text default null
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  applicant uuid;
  assigned uuid;
  state text;
  number text;
  new_id uuid;
begin
  perform public.verification_need_support();
  if p_subject_type = 'seller_application' then
    if p_role <> 'applicant' then
      raise exception 'A seller application has one person to call: the applicant.' using errcode = 'check_violation';
    end if;
    select a.user_id, a.assigned_to, a.status into applicant, assigned, state from public.seller_applications a where a.id = p_subject_id;
    if applicant is not null then
      perform public.seller_need_not_own((select a from public.seller_applications a where a.id = p_subject_id));
    end if;
  elsif p_subject_type = 'business_application' then
    if p_role not in ('business', 'representative', 'director_or_owner') then
      raise exception 'Choose who was called.' using errcode = 'check_violation';
    end if;
    select a.user_id, a.assigned_to, a.status into applicant, assigned, state from public.business_applications a where a.id = p_subject_id;
    if applicant is not null then
      perform public.business_need_not_own((select a from public.business_applications a where a.id = p_subject_id));
    end if;
  else
    raise exception 'Unknown application type.' using errcode = 'check_violation';
  end if;
  if applicant is null then
    raise exception 'Application not found.' using errcode = 'no_data_found';
  end if;
  if state <> 'under_review' or assigned is distinct from uid then
    raise exception 'Claim the application before you record a call.' using errcode = 'check_violation';
  end if;
  if p_outcome not in ('call_attempted', 'call_answered', 'identity_confirmed', 'identity_not_confirmed',
                       'unreachable', 'belongs_to_another', 'follow_up_required') then
    raise exception 'Choose what happened on the call.' using errcode = 'check_violation';
  end if;
  if p_notes is null or char_length(btrim(p_notes)) < 5 then
    raise exception 'Write what was said on the call.' using errcode = 'check_violation';
  end if;

  if p_role = 'director_or_owner' then
    number := public.zm_phone_clean(p_number);
    if number is null then
      raise exception 'Type the number you called as +260XXXXXXXXX.' using errcode = 'check_violation';
    end if;
  else
    number := public.verification_number_for(p_subject_type, p_subject_id, p_role);
    if number is null then
      raise exception 'The applicant has not saved a number for this person yet.' using errcode = 'check_violation';
    end if;
  end if;

  insert into public.verification_contact_checks (subject_type, subject_id, contact_role, number_contacted, outcome, notes, officer_id)
  values (p_subject_type, p_subject_id, p_role, number, p_outcome, left(btrim(p_notes), 1000), uid)
  returning id into new_id;
  -- The applicant's history sees only that contact was attempted, never what was said.
  perform public.verification_log(p_subject_type, p_subject_id, applicant, 'contact_recorded', null, null, p_role || ': ' || p_outcome, false);
  perform public.write_audit('verification.contact_recorded', 'user', applicant::text,
    jsonb_build_object('subject', p_subject_type, 'application_id', p_subject_id, 'role', p_role, 'outcome', p_outcome));
  return new_id;
end;
$$;

-- Verification staff only. Opening this is itself written to the audit log, because it shows private numbers.
create function public.verification_contact_overview(p_subject_type text, p_subject_id uuid)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  applicant uuid;
  result jsonb;
begin
  perform public.verification_need_support();
  if p_subject_type = 'seller_application' then
    select a.user_id into applicant from public.seller_applications a where a.id = p_subject_id;
  elsif p_subject_type = 'business_application' then
    select a.user_id into applicant from public.business_applications a where a.id = p_subject_id;
  else
    raise exception 'Unknown application type.' using errcode = 'check_violation';
  end if;
  if applicant is null then
    raise exception 'Application not found.' using errcode = 'no_data_found';
  end if;
  result := jsonb_build_object(
    'numbers', case p_subject_type
      when 'seller_application' then jsonb_build_array(jsonb_build_object('role', 'applicant', 'number', public.verification_number_for(p_subject_type, p_subject_id, 'applicant')))
      else jsonb_build_array(
        jsonb_build_object('role', 'business', 'number', public.verification_number_for(p_subject_type, p_subject_id, 'business')),
        jsonb_build_object('role', 'representative', 'number', public.verification_number_for(p_subject_type, p_subject_id, 'representative'))) end,
    'preferred', case p_subject_type
      when 'seller_application' then (select pv.preferred_contact from public.seller_application_private pv where pv.application_id = p_subject_id)
      else (select pv.preferred_contact from public.business_application_private pv where pv.application_id = p_subject_id) end,
    'email', (select u.email from auth.users u where u.id = applicant),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'role', c.contact_role, 'number', c.number_contacted, 'outcome', c.outcome,
                                          'notes', c.notes, 'officer', coalesce(p.display_name, 'Staff'), 'at', c.called_at) order by c.called_at desc)
        from public.verification_contact_checks c left join public.profiles p on p.id = c.officer_id
       where c.subject_type = p_subject_type and c.subject_id = p_subject_id), '[]'::jsonb));
  perform public.write_audit('verification.contacts_viewed', 'user', applicant::text,
    jsonb_build_object('subject', p_subject_type, 'application_id', p_subject_id));
  return result;
end;
$$;

create function public.seller_application_record_check(p_id uuid, p_check text, p_result text, p_notes text)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  a public.seller_applications;
  new_id uuid;
begin
  perform public.verification_need_support();
  select * into a from public.seller_applications where id = p_id and status = 'under_review' for update;
  if not found then
    raise exception 'That application is not under review.' using errcode = 'no_data_found';
  end if;
  perform public.seller_need_not_own(a);
  if a.assigned_to is distinct from (select auth.uid()) then
    raise exception 'Claim the application first.' using errcode = 'check_violation';
  end if;
  if p_check not in ('name_matches_id', 'photo_matches_selfie', 'id_number_consistent', 'documents_genuine',
                     'address_proof_matches', 'address_proof_recent')
     or p_result not in ('passed', 'failed', 'inconclusive') then
    raise exception 'Choose a check and a result.' using errcode = 'check_violation';
  end if;
  if p_notes is null or char_length(btrim(p_notes)) < 5 then
    raise exception 'Write what you found.' using errcode = 'check_violation';
  end if;
  insert into public.seller_application_checks (application_id, check_type, result, notes, checked_by)
  values (a.id, p_check, p_result, left(btrim(p_notes), 1000), (select auth.uid())) returning id into new_id;
  perform public.verification_log('seller_application', a.id, a.user_id, 'check_recorded', null, null, p_check || ': ' || p_result, false);
  perform public.write_audit('verification.check_recorded', 'user', a.user_id::text,
    jsonb_build_object('application_id', a.id, 'check', p_check, 'result', p_result));
  return new_id;
end;
$$;

-- The business version already existed; it now knows the two new kinds and writes to the audit log.
create or replace function public.business_application_record_check(p_id uuid, p_check text, p_result text, p_notes text)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  a public.business_applications;
  new_id uuid;
begin
  perform public.verification_need_support();
  select * into a from public.business_applications where id = p_id and status = 'under_review' for update;
  if not found then
    raise exception 'That application is not under review.' using errcode = 'no_data_found';
  end if;
  perform public.business_need_not_own(a);
  if a.assigned_to is distinct from (select auth.uid()) then
    raise exception 'Claim the application first.' using errcode = 'check_violation';
  end if;
  if p_check not in ('registry_lookup', 'tpin_check', 'phone_call', 'video_call', 'address_check', 'authority_confirmed',
                     'permit_check', 'ownership_review', 'trading_activity', 'other')
     or p_result not in ('passed', 'failed', 'inconclusive') then
    raise exception 'Choose a check and a result.' using errcode = 'check_violation';
  end if;
  if p_notes is null or char_length(btrim(p_notes)) < 5 then
    raise exception 'Write what you found.' using errcode = 'check_violation';
  end if;
  insert into public.business_application_checks (application_id, check_type, result, notes, checked_by)
  values (a.id, p_check, p_result, left(btrim(p_notes), 1000), (select auth.uid())) returning id into new_id;
  perform public.verification_log('business_application', a.id, a.user_id, 'check_recorded', null, null, p_check || ': ' || p_result, false);
  perform public.write_audit('verification.check_recorded', 'user', a.user_id::text,
    jsonb_build_object('application_id', a.id, 'check', p_check, 'result', p_result));
  return new_id;
end;
$$;

-- Everything an officer needs to see the whole picture in one call: the checklist with the latest result for each item.
create function public.verification_checklist(p_subject_type text, p_subject_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  result jsonb;
begin
  perform public.verification_need_support();
  if p_subject_type = 'seller_application' then
    select coalesce(jsonb_agg(jsonb_build_object('check', t.check_type, 'result', l.result, 'notes', l.notes, 'at', l.checked_at) order by t.check_type), '[]'::jsonb)
      into result
      from unnest(array['name_matches_id', 'photo_matches_selfie', 'id_number_consistent', 'documents_genuine',
                        'address_proof_matches', 'address_proof_recent']) as t(check_type)
      left join lateral (select k.result, k.notes, k.checked_at from public.seller_application_checks k
                          where k.application_id = p_subject_id and k.check_type = t.check_type
                          order by k.checked_at desc limit 1) l on true;
  elsif p_subject_type = 'business_application' then
    select coalesce(jsonb_agg(jsonb_build_object('check', t.check_type, 'result', l.result, 'notes', l.notes, 'at', l.checked_at) order by t.check_type), '[]'::jsonb)
      into result
      from unnest(array['registry_lookup', 'tpin_check', 'authority_confirmed', 'address_check', 'ownership_review',
                        'trading_activity', 'permit_check', 'phone_call', 'video_call', 'other']) as t(check_type)
      left join lateral (select k.result, k.notes, k.checked_at from public.business_application_checks k
                          where k.application_id = p_subject_id and k.check_type = t.check_type
                          order by k.checked_at desc limit 1) l on true;
  else
    raise exception 'Unknown application type.' using errcode = 'check_violation';
  end if;
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- 5. Guards that cannot be bypassed
-- ---------------------------------------------------------------------------
-- The latest call outcome that carries a decision must be "identity confirmed" and must have been made to the number
-- the applicant has on file now. Attempts and follow-ups do not change the answer. A later "wrong person" or
-- "not confirmed" outcome cancels an earlier confirmation.
create function public.verification_contact_confirmed(p_type text, p_id uuid, p_role text)
returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare
  last_result record;
  current_number text := public.verification_number_for(p_type, p_id, p_role);
begin
  if current_number is null then
    return false;
  end if;
  select c.outcome, c.number_contacted into last_result
    from public.verification_contact_checks c
   where c.subject_type = p_type and c.subject_id = p_id and c.contact_role = p_role
     and c.outcome in ('identity_confirmed', 'identity_not_confirmed', 'belongs_to_another', 'unreachable')
   order by c.called_at desc limit 1;
  return found and last_result.outcome = 'identity_confirmed' and last_result.number_contacted = current_number;
end;
$$;

-- Latest result of a check type: true only when it is "passed". Failed and inconclusive both block.
create function public.business_check_passed(p_id uuid, p_type text)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select k.result = 'passed' from public.business_application_checks k
                    where k.application_id = p_id and k.check_type = p_type order by k.checked_at desc limit 1), false)
$$;

create function public.seller_check_passed(p_id uuid, p_type text)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select k.result = 'passed' from public.seller_application_checks k
                    where k.application_id = p_id and k.check_type = p_type order by k.checked_at desc limit 1), false)
$$;

-- Sending an application: a usable telephone number and a preferred contact method are required.
create function public.seller_application_submit_guard()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'submitted' and old.status in ('draft', 'additional_information_required') then
    if public.verification_number_for('seller_application', new.id, 'applicant') is null then
      raise exception 'Add your telephone number so we can call you. It stays private.' using errcode = 'check_violation';
    end if;
    if (select pv.preferred_contact from public.seller_application_private pv where pv.application_id = new.id) is null then
      raise exception 'Choose how we should contact you.' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;
create trigger seller_applications_submit_guard before update of status on public.seller_applications
  for each row execute function public.seller_application_submit_guard();

create function public.business_application_submit_guard()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'submitted' and old.status in ('draft', 'additional_information_required') then
    if public.zm_phone_clean(new.phone) is null then
      raise exception 'Add the business telephone number as +260XXXXXXXXX.' using errcode = 'check_violation';
    end if;
    new.phone := public.zm_phone_clean(new.phone);
    if public.verification_number_for('business_application', new.id, 'representative') is null then
      raise exception 'Add the representative''s own telephone number so we can call them.' using errcode = 'check_violation';
    end if;
    if (select pv.preferred_contact from public.business_application_private pv where pv.application_id = new.id) is null then
      raise exception 'Choose how we should contact you.' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;
create trigger business_applications_submit_guard before update of status on public.business_applications
  for each row execute function public.business_application_submit_guard();

-- Approving a seller. Whatever function asks for it, these must all be true.
create function public.seller_application_approval_guard()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  missing text[];
  k text;
begin
  select coalesce(array_agg(n), '{}') into missing from unnest(public.seller_required_kinds(new.id_type)) n where not exists (
    select 1 from public.verification_documents d where d.subject_type = 'seller_application' and d.subject_id = new.id
       and d.kind = n and d.review_status = 'accepted' and d.scan_status = 'clean' and d.deleted_at is null);
  if array_length(missing, 1) > 0 then
    raise exception 'These documents are not accepted yet: %.', array_to_string(missing, ', ') using errcode = 'check_violation';
  end if;
  if not public.verification_contact_confirmed('seller_application', new.id, 'applicant') then
    raise exception 'A call that confirmed the applicant''s identity must be recorded first.' using errcode = 'check_violation';
  end if;
  select coalesce(array_agg(c), '{}') into missing
    from unnest(array['name_matches_id', 'photo_matches_selfie', 'id_number_consistent', 'documents_genuine',
                      'address_proof_matches', 'address_proof_recent']) c
   where not public.seller_check_passed(new.id, c);
  if array_length(missing, 1) > 0 then
    raise exception 'These identity checks are not recorded as passed: %.', array_to_string(missing, ', ') using errcode = 'check_violation';
  end if;
  if new.risk_level is null then
    raise exception 'The risk assessment is not complete.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.seller_agreement_acceptances c join public.seller_agreements g on g.version = c.version and g.is_current
                  where c.user_id = new.user_id) then
    raise exception 'The applicant has not accepted the current seller agreement.' using errcode = 'check_violation';
  end if;
  foreach k in array array['sells_only_legal_goods', 'no_counterfeit_or_stolen', 'information_is_true', 'will_honour_returns'] loop
    if coalesce(new.declarations ->> k, '') <> 'true' then
      raise exception 'The applicant has not accepted every declaration.' using errcode = 'check_violation';
    end if;
  end loop;
  if (new.risk_level = 'high' or new.escalated) then
    if not exists (select 1 from public.verification_interviews i where i.subject_type = 'seller_application'
                    and i.subject_id = new.id and i.outcome = 'passed') then
      raise exception 'A higher-risk application needs an interview that passed.' using errcode = 'check_violation';
    end if;
    if new.first_approved_by is null or new.first_approved_by = new.decided_by then
      raise exception 'A higher-risk application needs two different officers.' using errcode = 'check_violation';
    end if;
  end if;
  if new.decided_by is not null and new.decided_by = new.user_id then
    raise exception 'You cannot approve your own application.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;
create trigger seller_applications_approval_guard before update of status on public.seller_applications
  for each row when (old.status = 'under_review' and new.status = 'approved')
  execute function public.seller_application_approval_guard();

-- Approving a business or informal trader.
create function public.business_application_approval_guard()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  missing text[];
  required text[];
  pv public.business_application_private;
  owners numeric;
  k text;
begin
  select * into pv from public.business_application_private where application_id = new.id;
  select coalesce(array_agg(n), '{}') into missing from unnest(public.business_required_kinds(new.route, new.rep_is_director)) n where not exists (
    select 1 from public.verification_documents d where d.subject_type = 'business_application' and d.subject_id = new.id
       and d.kind = n and d.review_status = 'accepted' and d.scan_status = 'clean' and d.deleted_at is null);
  if array_length(missing, 1) > 0 then
    raise exception 'These documents are not accepted yet: %.', array_to_string(missing, ', ') using errcode = 'check_violation';
  end if;

  if new.route = 'registered' then
    required := array['registry_lookup', 'tpin_check', 'authority_confirmed', 'address_check', 'ownership_review'];
    if exists (select 1 from public.business_application_permits p where p.application_id = new.id) then
      required := required || array['permit_check'];
    end if;
    if not public.verification_contact_confirmed('business_application', new.id, 'business') then
      raise exception 'A call to the business that confirmed it is reachable must be recorded first.' using errcode = 'check_violation';
    end if;
  else
    required := array['address_check', 'trading_activity', 'authority_confirmed'];
  end if;
  if not public.verification_contact_confirmed('business_application', new.id, 'representative') then
    raise exception 'A call that confirmed the representative''s identity must be recorded first.' using errcode = 'check_violation';
  end if;
  select coalesce(array_agg(c), '{}') into missing from unnest(required) c where not public.business_check_passed(new.id, c);
  if array_length(missing, 1) > 0 then
    raise exception 'These checks are not recorded as passed: %.', array_to_string(missing, ', ') using errcode = 'check_violation';
  end if;

  if new.route = 'registered' then
    if not exists (select 1 from public.business_application_parties p where p.application_id = new.id and p.kind = 'director') then
      raise exception 'At least one director must be listed.' using errcode = 'check_violation';
    end if;
    select coalesce(sum(p.ownership_pct), 0) into owners from public.business_application_parties p
     where p.application_id = new.id and p.kind = 'beneficial_owner';
    if owners <> 100 then
      raise exception 'Beneficial ownership must add up to 100 percent (it adds up to % now).', owners using errcode = 'check_violation';
    end if;
  end if;
  if new.risk_level is null then
    raise exception 'The risk assessment is not complete.' using errcode = 'check_violation';
  end if;
  foreach k in array array['information_is_true', 'authorised_to_apply', 'sells_only_legal_goods', 'no_counterfeit_or_stolen', 'will_honour_returns'] loop
    if coalesce(new.declarations ->> k, '') <> 'true' then
      raise exception 'The applicant has not accepted every declaration.' using errcode = 'check_violation';
    end if;
  end loop;
  if not exists (select 1 from public.verification_interviews i where i.subject_type = 'business_application'
                  and i.subject_id = new.id and i.outcome = 'passed') then
    raise exception 'An interview that passed is needed.' using errcode = 'check_violation';
  end if;
  if (new.risk_level = 'high' or new.escalated) and (new.first_approved_by is null or new.first_approved_by = new.decided_by) then
    raise exception 'A higher-risk application needs two different officers.' using errcode = 'check_violation';
  end if;
  if new.decided_by is not null and new.decided_by = new.user_id then
    raise exception 'You cannot approve your own application.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;
create trigger business_applications_approval_guard before update of status on public.business_applications
  for each row when (old.status = 'under_review' and new.status = 'approved')
  execute function public.business_application_approval_guard();

-- ---------------------------------------------------------------------------
-- 6. Permissions
-- ---------------------------------------------------------------------------
revoke execute on function
  public.zm_phone_clean(text), public.verification_record_immutable(), public.verification_number_for(text, uuid, text),
  public.verification_contact_confirmed(text, uuid, text), public.business_check_passed(uuid, text), public.seller_check_passed(uuid, text),
  public.seller_application_submit_guard(), public.business_application_submit_guard(),
  public.seller_application_approval_guard(), public.business_application_approval_guard(),
  public.seller_application_set_contact(text, text), public.business_application_set_contact(uuid, text, text, text),
  public.verification_record_contact(text, uuid, text, text, text, text), public.verification_contact_overview(text, uuid),
  public.seller_application_record_check(uuid, text, text, text), public.business_application_record_check(uuid, text, text, text),
  public.verification_checklist(text, uuid)
  from public, anon, authenticated;
grant execute on function
  public.seller_application_set_contact(text, text), public.business_application_set_contact(uuid, text, text, text),
  public.verification_record_contact(text, uuid, text, text, text, text), public.verification_contact_overview(text, uuid),
  public.seller_application_record_check(uuid, text, text, text), public.business_application_record_check(uuid, text, text, text),
  public.verification_checklist(text, uuid)
  to authenticated;
