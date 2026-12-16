-- 0096: guided verification. Every question a staff member asks (on a call, in an interview, when checking documents or
-- reviewing a listing) now comes from the system, and the system works out the result itself.
--
-- How it works
--   * Staff start a GUIDED STEP. The system gives them the questions, one at a time, in a fixed order, worded by us.
--   * Staff type only what the person said (or what they see on the document or listing). They are never shown the
--     application's own answer. The system compares the two behind the scenes.
--   * Pass / fail is decided by the system. The officer also says how they think it went; if they say "passed" while the
--     answers disagree, the step is recorded as FAILED, the conflict is kept, and the tech admins are alerted.
--   * Other things the system catches: answers typed far too quickly, the whole step done too fast, the same free-text
--     answer reused on many applications, documents never opened before being "checked", retrying after a failure
--     (a different officer must repeat a failed step), and a listing that contains a phone number or banned word that the
--     moderator said was not there.
--   * Calls, interviews, document checks and listing approvals can no longer be recorded any other way: direct recording
--     is refused (setting verification.require_scripts = 1).
--
-- The question wording is ours to maintain: it changes only through a new migration, so staff can never change a question.
-- Wording should be reviewed by the owner and a Zambian lawyer before use with real applicants.

insert into public.platform_settings (key, value, note) values
  ('verification.require_scripts', '1', 'When 1, calls, interviews, document checks and listing approvals can only be recorded through the guided steps.'),
  ('verification.min_answer_gap_seconds', '2', 'Answers typed faster than this, several times in one step, make the step inconclusive.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Tables (closed: no grants, reached only through the functions below)
-- ---------------------------------------------------------------------------

create table public.verification_scripts (
  script text primary key,
  title text not null,
  subject_type text not null check (subject_type in ('seller_application', 'business_application', 'listing')),
  role text,
  min_seconds integer not null default 30,
  intro text not null
);

create table public.verification_questions (
  id integer generated always as identity primary key,
  script text not null references public.verification_scripts (script),
  position integer not null,
  key text not null,
  short text not null,
  prompt text not null,
  help text,
  kind text not null check (kind in ('yes_no', 'choice', 'text', 'number', 'date', 'category')),
  choices jsonb,
  compare text,
  mode text,
  critical boolean not null default false,
  expect text,
  flag_values text[] not null default '{}',
  stop_values text[] not null default '{}',
  check_type text,
  needs_doc text[] not null default '{}',
  applies_if text,
  reason_code text,
  unique (script, key),
  unique (script, position)
);

create table public.verification_sessions (
  id uuid primary key default gen_random_uuid(),
  script text not null references public.verification_scripts (script),
  subject_type text not null check (subject_type in ('seller_application', 'business_application', 'listing')),
  subject_id uuid not null,
  officer_id uuid not null references public.profiles (id),
  started_at timestamptz not null default clock_timestamp(),
  finished_at timestamptz,
  status text not null default 'open' check (status in ('open', 'finished', 'abandoned')),
  stop_value text,
  outcome text check (outcome in ('passed', 'failed', 'inconclusive', 'not_reached')),
  computed_outcome text,
  claimed_outcome text check (claimed_outcome in ('passed', 'failed', 'inconclusive')),
  conflict boolean not null default false,
  reasons text[] not null default '{}',
  has_mismatch boolean not null default false,
  suggested_reason text,
  duration_seconds integer
);
create index verification_sessions_subject_idx on public.verification_sessions (subject_type, subject_id, script, started_at desc);
create index verification_sessions_conflict_idx on public.verification_sessions (finished_at desc) where conflict;

create table public.verification_session_answers (
  id bigint generated always as identity primary key,
  session_id uuid not null references public.verification_sessions (id) on delete cascade,
  question_id integer not null references public.verification_questions (id),
  answer text not null,
  result text not null check (result in ('ok', 'mismatch', 'flag')),
  answered_at timestamptz not null default clock_timestamp(),
  unique (session_id, question_id)
);

create table public.verification_request_templates (
  key text primary key,
  subject_type text not null check (subject_type in ('seller_application', 'business_application')),
  position integer not null,
  text text not null check (char_length(text) between 10 and 300),
  document_kinds text[] not null default '{}'
);

alter table public.verification_scripts enable row level security;
alter table public.verification_questions enable row level security;
alter table public.verification_sessions enable row level security;
alter table public.verification_session_answers enable row level security;
alter table public.verification_request_templates enable row level security;
revoke all on public.verification_scripts, public.verification_questions, public.verification_sessions,
  public.verification_session_answers, public.verification_request_templates from anon, authenticated;

-- Answers and finished sessions never change; questions never change through the app.
create function public.verification_session_frozen()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_table_name = 'verification_session_answers' then
    if tg_op = 'UPDATE' or (tg_op = 'DELETE' and exists (select 1 from public.verification_sessions s where s.id = old.session_id)) then
      raise exception 'Recorded answers cannot be changed.' using errcode = 'insufficient_privilege';
    end if;
    return coalesce(new, old);
  end if;
  if tg_op = 'DELETE' then
    raise exception 'Verification sessions cannot be deleted.' using errcode = 'insufficient_privilege';
  end if;
  if old.status in ('finished', 'abandoned') then
    raise exception 'A finished step cannot be changed.' using errcode = 'insufficient_privilege';
  end if;
  return new;
end;
$$;
create trigger verification_session_answers_frozen before update or delete on public.verification_session_answers
  for each row execute function public.verification_session_frozen();
create trigger verification_sessions_frozen before update or delete on public.verification_sessions
  for each row execute function public.verification_session_frozen();

-- ---------------------------------------------------------------------------
-- 2. Comparison helpers
-- ---------------------------------------------------------------------------

create function public.zm_norm(p text) returns text language sql immutable set search_path = ''
as $$ select btrim(regexp_replace(regexp_replace(lower(coalesce(p, '')), '[^a-z0-9]+', ' ', 'g'), '\s+', ' ', 'g')) $$;

create function public.zm_alnum(p text) returns text language sql immutable set search_path = ''
as $$ select regexp_replace(lower(coalesce(p, '')), '[^a-z0-9]', '', 'g') $$;

-- Same person's name: every word of the shorter name appears in the longer one (order and middle names do not matter).
create function public.zm_names_match(a text, b text) returns boolean
language plpgsql immutable set search_path = ''
as $$
declare
  ta text[] := string_to_array(public.zm_norm(a), ' ');
  tb text[] := string_to_array(public.zm_norm(b), ' ');
  shorter text[];
  longer text[];
begin
  if coalesce(array_length(ta, 1), 0) = 0 or coalesce(array_length(tb, 1), 0) = 0 or public.zm_norm(a) = '' or public.zm_norm(b) = '' then
    return false;
  end if;
  if array_length(ta, 1) <= array_length(tb, 1) then shorter := ta; longer := tb; else shorter := tb; longer := ta; end if;
  if array_length(shorter, 1) < least(2, array_length(longer, 1)) then return false; end if;
  return not exists (select 1 from unnest(shorter) t where t <> all (longer));
end;
$$;

create function public.verification_condition_rank(p text) returns integer language sql immutable set search_path = ''
as $$ select case p when 'new' then 0 when 'used_like_new' then 1 when 'used_good' then 2 when 'used_fair' then 3 else null end $$;

-- What the application (or listing) says, for a named field. Only the database ever sees this.
create function public.verification_expected(p_type text, p_id uuid, p_field text) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  s public.seller_applications;
  b public.business_applications;
  l public.listings;
  bp public.business_application_private;
  txt text;
begin
  if p_type = 'seller_application' then
    select * into s from public.seller_applications where id = p_id;
    if not found then return null; end if;
    return case p_field
      when 'legal_name' then s.legal_name
      when 'id_type' then s.id_type
      when 'id_number' then (select public.zm_alnum(v.id_number) from public.seller_application_private v where v.application_id = s.id)
      when 'id_tail' then (select right(public.zm_alnum(v.id_number), 4) from public.seller_application_private v where v.application_id = s.id)
      when 'address' then (select v.residential_address from public.seller_application_private v where v.application_id = s.id)
      when 'area' then (select loc.town || ' ' || coalesce(loc.area, '') from public.locations loc where loc.id = s.selling_location_id)
      when 'catalogue' then s.expected_catalogue_size::text
      when 'sourcing_type' then s.sourcing_type
      when 'categories' then (select string_agg(distinct coalesce(par.slug, c.slug), ',') from public.categories c
                               left join public.categories par on par.id = c.parent_id where c.id = any (s.category_ids))
    end;
  elsif p_type = 'business_application' then
    select * into b from public.business_applications where id = p_id;
    if not found then return null; end if;
    select * into bp from public.business_application_private where application_id = b.id;
    return case p_field
      when 'trading_name' then b.trading_name
      when 'legal_name' then b.legal_name
      when 'pacra' then public.zm_alnum(b.pacra_number)
      when 'pacra_tail' then right(public.zm_alnum(b.pacra_number), 4)
      when 'tpin' then public.zm_alnum(bp.tpin)
      when 'tpin_tail' then right(public.zm_alnum(bp.tpin), 3)
      when 'address' then b.physical_address
      when 'trading_place' then b.trading_place
      when 'years' then b.years_trading::text
      when 'rep_name' then b.rep_name
      when 'rep_role' then b.rep_role
      when 'rep_director' then case when b.rep_is_director then 'yes' else 'no' end
      when 'rep_id_tail' then right(public.zm_alnum(bp.rep_id_number), 4)
      when 'directors' then (select count(*)::text from public.business_application_parties pt where pt.application_id = b.id and pt.kind = 'director')
      when 'categories' then (select string_agg(distinct coalesce(par.slug, c.slug), ',') from public.categories c
                               left join public.categories par on par.id = c.parent_id where c.id = any (b.category_ids))
    end;
  elsif p_type = 'listing' then
    select * into l from public.listings where id = p_id;
    if not found then return null; end if;
    txt := lower(l.title || ' ' || coalesce(l.description, ''));
    return case p_field
      when 'category' then (select coalesce(par.slug, c.slug) from public.categories c left join public.categories par on par.id = c.parent_id where c.id = l.category_id)
      when 'condition' then l.condition::text
      -- The system looks for a phone number, e-mail, link or messaging app in the words itself.
      when 'contact_found' then case when txt ~ '(\+?260|\m0)[ -]?[79][0-9]{2}[ -]?[0-9]{3}[ -]?[0-9]{3}' or txt ~ '[0-9]{9,}'
                                          or txt ~ '@' or txt ~ 'https?://|www\.|\.com\M|\.zm\M' or txt ~ 'whats ?app|telegram|call me|text me|inbox me'
                                     then 'yes' else 'no' end
      when 'banned_found' then case when exists (select 1 from public.prohibited_terms t where t.is_active
                                       and txt like '%' || lower(t.term) || '%') then 'yes' else 'no' end
    end;
  end if;
  return null;
end;
$$;
revoke all on function public.verification_expected(text, uuid, text) from public, anon, authenticated;

create function public.verification_matches(p_mode text, p_answer text, p_expected text) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
declare
  a text := btrim(coalesce(p_answer, ''));
  months integer := public.setting_numeric('verification.address_proof_max_months', 3)::integer;
  eq text[];
  aa text[];
  hit integer;
  total integer;
begin
  if p_mode = 'recent' then
    return a::date <= current_date and a::date >= (current_date - make_interval(months => months))::date;
  elsif p_mode = 'notexpired' then
    return a::date >= current_date;
  end if;
  if p_expected is null then return false; end if;
  return case p_mode
    when 'name' then public.zm_names_match(a, p_expected)
    when 'text' then public.zm_norm(a) = public.zm_norm(p_expected)
    when 'alnum' then public.zm_alnum(a) = public.zm_alnum(p_expected)
    when 'tail' then public.zm_alnum(a) = public.zm_alnum(p_expected)
    when 'choice' then a = p_expected
    when 'in_list' then a = any (string_to_array(p_expected, ','))
    when 'numexact' then a::numeric = p_expected::numeric
    when 'years' then abs(a::numeric - p_expected::numeric) <= 1
    when 'num3x' then a::numeric between p_expected::numeric / 3 and greatest(p_expected::numeric * 3, 3)
    when 'cond1' then abs(public.verification_condition_rank(a) - public.verification_condition_rank(p_expected)) <= 1
    when 'detect' then p_expected = 'no' or a = 'yes'
    when 'area' then exists (select 1 from unnest(string_to_array(public.zm_norm(p_expected), ' ')) t
                              where char_length(t) >= 3 and t = any (string_to_array(public.zm_norm(a), ' ')))
    when 'overlap' then (
      select coalesce(sum((t = any (string_to_array(public.zm_norm(a), ' ')))::int), 0) * 2 >= greatest(count(*), 1)
        from unnest(string_to_array(public.zm_norm(p_expected), ' ')) t where char_length(t) >= 3)
    else false
  end;
end;
$$;
revoke all on function public.verification_matches(text, text, text) from public, anon, authenticated;

create function public.verification_applies(p_type text, p_id uuid, p_cond text) returns boolean
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_cond is null then return true; end if;
  if p_type = 'business_application' then
    if p_cond = 'registered' then return exists (select 1 from public.business_applications b where b.id = p_id and b.route = 'registered'); end if;
    if p_cond = 'informal' then return exists (select 1 from public.business_applications b where b.id = p_id and b.route = 'informal_trader'); end if;
    if p_cond = 'permits' then return exists (select 1 from public.business_application_permits x where x.application_id = p_id); end if;
  elsif p_type = 'seller_application' then
    if p_cond = 'nrc' then return exists (select 1 from public.seller_applications a where a.id = p_id and a.id_type = 'nrc'); end if;
    if p_cond = 'passport' then return exists (select 1 from public.seller_applications a where a.id = p_id and a.id_type = 'passport'); end if;
  end if;
  return false;
end;
$$;
revoke all on function public.verification_applies(text, uuid, text) from public, anon, authenticated;

-- Words with the situation filled in. Only facts the officer already sees: never the answer being tested.
create function public.verification_render(p_type text, p_id uuid, p_text text) returns text
language plpgsql stable security definer set search_path = ''
as $$
declare out text := p_text;
begin
  if p_type = 'business_application' then
    out := replace(out, '{business}', coalesce((select b.trading_name from public.business_applications b where b.id = p_id), 'the business'));
    out := replace(out, '{rep}', coalesce((select b.rep_name from public.business_applications b where b.id = p_id), 'the representative'));
  elsif p_type = 'listing' then
    out := replace(out, '{title}', coalesce((select l.title from public.listings l where l.id = p_id), 'the item'));
    out := replace(out, '{price}', coalesce((select 'K' || trim(to_char(l.price_zmw, 'FM999,999,999.##')) from public.listings l where l.id = p_id), ''));
  end if;
  return out;
end;
$$;
revoke all on function public.verification_render(text, uuid, text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. The question lists
-- ---------------------------------------------------------------------------

insert into public.verification_scripts (script, title, subject_type, role, min_seconds, intro) values
  ('seller_call', 'Call the applicant', 'seller_application', 'applicant', 90,
   'Call the number on the application. Ask every question exactly as written. Do not hint at the answer or read the application out. Type what the person says.'),
  ('seller_interview', 'Interview the applicant (higher risk)', 'seller_application', 'applicant', 120,
   'This is the longer interview for a higher-risk application. Ask each question exactly as written and type what the person says.'),
  ('seller_docs', 'Check the documents', 'seller_application', null, 60,
   'Open each document the question names, then type what you see on the document. Do not copy from the application.'),
  ('business_line_call', 'Call the business line', 'business_application', 'business', 60,
   'Call the business number. Ask every question exactly as written. Type what the person says.'),
  ('business_rep_call', 'Call the representative', 'business_application', 'representative', 90,
   'Call the representative''s number. Ask every question exactly as written. Type what the person says.'),
  ('business_interview', 'Interview the representative (higher risk)', 'business_application', 'representative', 120,
   'This is the longer interview for a higher-risk business. Ask each question exactly as written and type what the person says.'),
  ('business_docs', 'Check the business documents', 'business_application', null, 60,
   'Open each document the question names, then type what you see on it. Do not copy from the application.'),
  ('listing_review', 'Review the listing', 'listing', null, 20,
   'Open every photo and read the title and description. Answer from what you see. The system also checks the words itself.'),
  ('listing_seller_call', 'Call the seller about a listing', 'listing', 'seller', 45,
   'Call the seller. Ask every question exactly as written and type what the seller says.');

-- Seller call
insert into public.verification_questions (script, position, key, short, prompt, kind, choices, compare, mode, critical, expect, flag_values, stop_values) values
  ('seller_call', 1, 'who', 'Who answered', 'Call the number. Who answered?', 'choice',
   '[{"value":"applicant","label":"The applicant"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]',
   null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}'),
  ('seller_call', 2, 'consent', 'Agreed to talk', 'Say: "This is YOUcart. We are checking a seller application. Do you have a few minutes to answer some questions?"', 'choice',
   '[{"value":"yes","label":"Yes, can talk now"},{"value":"call_back","label":"No, asked me to call back"}]', null, null, false, null, '{}', '{call_back}'),
  ('seller_call', 3, 'name', 'Full name', 'Ask: "What is your full name, as it appears on your ID?" Type exactly what they say.', 'text', null, 'legal_name', 'name', true, null, '{}', '{}'),
  ('seller_call', 4, 'id_type', 'ID type', 'Ask: "Which ID did you use for your application: an NRC or a passport?"', 'choice',
   '[{"value":"nrc","label":"NRC"},{"value":"passport","label":"Passport"}]', 'id_type', 'choice', true, null, '{}', '{}'),
  ('seller_call', 5, 'id_tail', 'ID number ending', 'Ask: "Please read me the last four letters or numbers of your ID number." Type them exactly.', 'text', null, 'id_tail', 'tail', true, null, '{}', '{}'),
  ('seller_call', 6, 'area', 'Where they sell from', 'Ask: "Which town or area will you sell from?"', 'text', null, 'area', 'area', false, null, '{}', '{}'),
  ('seller_call', 7, 'what', 'Kind of items', 'Ask: "What kind of items will you sell?" Pick the closest group.', 'category', null, 'categories', 'in_list', false, null, '{}', '{}'),
  ('seller_call', 8, 'count', 'How many items', 'Ask: "About how many different items do you expect to list in your first month?" Type the number.', 'number', null, 'catalogue', 'num3x', false, null, '{}', '{}'),
  ('seller_call', 9, 'sourcing', 'Where stock comes from', 'Ask: "Where do you get the items you sell?"', 'choice',
   '[{"value":"own_goods","label":"My own things"},{"value":"local_purchase","label":"I buy them locally"},{"value":"import","label":"I import them"},{"value":"manufacturer","label":"I make them"},{"value":"other","label":"Something else"}]',
   'sourcing_type', 'choice', false, null, '{}', '{}'),
  ('seller_call', 10, 'helped', 'Helped by someone', 'Ask: "Did anyone help you fill in the application, or tell you what to say?"', 'choice',
   '[{"value":"no","label":"No, I did it myself"},{"value":"family","label":"A family member helped"},{"value":"agent","label":"An agent or someone I pay"},{"value":"other","label":"Someone else"}]',
   null, null, false, null, '{agent,other}', '{}'),
  ('seller_call', 11, 'truth', 'Confirmed it is true', 'Say: "Can you confirm that everything in your application is true?"', 'yes_no', null, null, null, true, 'yes', '{}', '{}'),
  ('seller_call', 12, 'prompted', 'Sounded prompted', 'Think about the call. Did the person sound unsure, read from paper, or seem to be told what to say by someone else?', 'yes_no', null, null, null, false, null, '{yes}', '{}');

-- Seller interview (higher risk)
insert into public.verification_questions (script, position, key, short, prompt, kind, choices, compare, mode, critical, expect, flag_values, stop_values) values
  ('seller_interview', 1, 'who', 'Who answered', 'Call the number. Who answered?', 'choice',
   '[{"value":"applicant","label":"The applicant"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]',
   null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}'),
  ('seller_interview', 2, 'consent', 'Agreed to talk', 'Say: "This is YOUcart. We have a few more questions about your application. Do you have about ten minutes?"', 'choice',
   '[{"value":"yes","label":"Yes, can talk now"},{"value":"call_back","label":"No, asked me to call back"}]', null, null, false, null, '{}', '{call_back}'),
  ('seller_interview', 3, 'name', 'Full name', 'Ask: "Please say your full name, as it appears on your ID."', 'text', null, 'legal_name', 'name', true, null, '{}', '{}'),
  ('seller_interview', 4, 'sourcing', 'Where stock comes from', 'Ask: "Where do you get the items you sell?"', 'choice',
   '[{"value":"own_goods","label":"My own things"},{"value":"local_purchase","label":"I buy them locally"},{"value":"import","label":"I import them"},{"value":"manufacturer","label":"I make them"},{"value":"other","label":"Something else"}]',
   'sourcing_type', 'choice', true, null, '{}', '{}'),
  ('seller_interview', 5, 'supplier', 'Names a supplier', 'Ask: "Who is your main supplier, or where exactly do you buy from? Give a name or a place."', 'text', null, null, null, false, null, '{none,no,nobody,not sure,dont know,i dont know,n a}', '{}'),
  ('seller_interview', 6, 'last_cost', 'Last purchase price', 'Ask: "What did you pay for the last item you bought to sell, in Kwacha?" Type the number.', 'number', null, null, null, false, null, '{}', '{}'),
  ('seller_interview', 7, 'fault', 'If an item is faulty', 'Ask: "A buyer says the item you sent is faulty. What do you do?"', 'choice',
   '[{"value":"refund","label":"Refund the buyer"},{"value":"replace","label":"Replace or repair it"},{"value":"argue","label":"Argue it was not faulty"},{"value":"refuse","label":"Refuse or ignore the buyer"}]', null, null, false, null, '{refuse}', '{}'),
  ('seller_interview', 8, 'banned_aware', 'Knows banned items', 'Ask: "Do you know that stolen, counterfeit, or illegal items are not allowed?"', 'yes_no', null, null, null, true, 'yes', '{}', '{}'),
  ('seller_interview', 9, 'wont_sell', 'Names an item they will not sell', 'Ask: "Name one item you will not sell on YOUcart." Type what they say.', 'text', null, null, null, false, null, '{none,nothing,no,not sure,dont know,i dont know}', '{}'),
  ('seller_interview', 10, 'delivery', 'How goods reach the buyer', 'Ask: "How will the buyer get the item?"', 'choice',
   '[{"value":"meet","label":"We meet in person"},{"value":"courier","label":"I send it by courier or bus"},{"value":"deliver","label":"I deliver it myself"},{"value":"supplier","label":"My supplier sends it"}]', null, null, false, null, '{supplier}', '{}'),
  ('seller_interview', 11, 'prompted', 'Sounded prompted', 'Think about the call. Did the person sound unsure, read from paper, or seem to be told what to say by someone else?', 'yes_no', null, null, null, false, null, '{yes}', '{}');

-- Seller documents
insert into public.verification_questions (script, position, key, short, prompt, kind, compare, mode, critical, expect, flag_values, check_type, needs_doc, applies_if) values
  ('seller_docs', 1, 'id_name', 'Name on the ID', 'Open the ID. Type the full name exactly as printed on it.', 'text', 'legal_name', 'name', true, null, '{}', 'name_matches_id', '{id_front,passport_page}', null),
  ('seller_docs', 2, 'id_number', 'Number on the ID', 'Type the ID number printed on the ID.', 'text', 'id_number', 'alnum', true, null, '{}', 'id_number_consistent', '{id_front,passport_page}', null),
  ('seller_docs', 3, 'selfie_same', 'Selfie is the same person', 'Open the selfie and the ID photo. Is it clearly the same person?', 'yes_no', null, null, true, 'yes', '{}', 'photo_matches_selfie', '{selfie_with_id}', null),
  ('seller_docs', 4, 'selfie_clear', 'Selfie shows face and ID', 'In the selfie, can you see the person''s face and the ID held next to it, both clear and readable?', 'yes_no', null, null, true, 'yes', '{}', 'photo_matches_selfie', '{selfie_with_id}', null),
  ('seller_docs', 5, 'edited', 'Signs of editing', 'Look closely at the ID. Do you see signs of editing: blurred name or number, uneven letters, cut edges, a pasted photo?', 'yes_no', null, null, true, 'no', '{}', 'documents_genuine', '{id_front,passport_page}', null),
  ('seller_docs', 6, 'unreadable', 'ID readable', 'Is any part of the ID cut off, covered, or too blurry to read?', 'yes_no', null, null, true, 'no', '{}', 'documents_genuine', '{id_front,passport_page}', null),
  ('seller_docs', 7, 'proof_name', 'Name on proof of address', 'Open the proof of address. Type the name printed on it.', 'text', 'legal_name', 'name', true, null, '{}', 'address_proof_matches', '{proof_of_address}', null),
  ('seller_docs', 8, 'proof_place', 'Place on proof of address', 'Type the street, area or town printed on the proof of address.', 'text', 'address', 'overlap', false, null, '{}', 'address_proof_matches', '{proof_of_address}', null),
  ('seller_docs', 9, 'proof_date', 'Date on proof of address', 'Type the date printed on the proof of address, as year-month-day (for example 2026-11-03).', 'date', null, 'recent', true, null, '{}', 'address_proof_recent', '{proof_of_address}', null);

-- Business calls
insert into public.verification_questions (script, position, key, short, prompt, kind, choices, compare, mode, critical, expect, flag_values, stop_values, applies_if) values
  ('business_line_call', 1, 'who', 'Who answered', 'Call the business number. Who answered?', 'choice',
   '[{"value":"business","label":"Someone at the business"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]',
   null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}', null),
  ('business_line_call', 2, 'consent', 'Agreed to talk', 'Say: "This is YOUcart. We are checking a business application. Do you have a few minutes?"', 'choice',
   '[{"value":"yes","label":"Yes, can talk now"},{"value":"call_back","label":"No, asked me to call back"}]', null, null, false, null, '{}', '{call_back}', null),
  ('business_line_call', 3, 'name', 'Business name', 'Ask: "What is the name of your business?"', 'text', null, 'trading_name', 'name', true, null, '{}', '{}', null),
  ('business_line_call', 4, 'place', 'Where it operates', 'Ask: "Where is the business located? Give the street, area or town."', 'text', null, 'address', 'overlap', false, null, '{}', '{}', 'registered'),
  ('business_line_call', 5, 'place_informal', 'Where it trades', 'Ask: "Where do you trade from? Give the market, street or area."', 'text', null, 'trading_place', 'overlap', false, null, '{}', '{}', 'informal'),
  ('business_line_call', 6, 'years', 'Years trading', 'Ask: "How many years has the business been trading?" Type the number.', 'number', null, 'years', 'years', false, null, '{}', '{}', null),
  ('business_line_call', 7, 'what', 'What they sell', 'Ask: "What does the business sell?" Pick the closest group.', 'category', null, 'categories', 'in_list', false, null, '{}', '{}', null),
  ('business_line_call', 8, 'in_charge', 'Person in charge', 'Ask: "Who is the person in charge of the business?" Type the name they say.', 'text', null, 'rep_name', 'name', true, null, '{}', '{}', null),
  ('business_rep_call', 1, 'who', 'Who answered', 'Call the representative''s number. Who answered?', 'choice',
   '[{"value":"representative","label":"The representative"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]',
   null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}', null),
  ('business_rep_call', 2, 'consent', 'Agreed to talk', 'Say: "This is YOUcart. We are checking a business application. Do you have a few minutes?"', 'choice',
   '[{"value":"yes","label":"Yes, can talk now"},{"value":"call_back","label":"No, asked me to call back"}]', null, null, false, null, '{}', '{call_back}', null),
  ('business_rep_call', 3, 'name', 'Representative name', 'Ask: "What is your full name?"', 'text', null, 'rep_name', 'name', true, null, '{}', '{}', null),
  ('business_rep_call', 4, 'role', 'Role in the business', 'Ask: "What is your role in the business?"', 'text', null, 'rep_role', 'overlap', false, null, '{}', '{}', null),
  ('business_rep_call', 5, 'director', 'Is a director', 'Ask: "Are you a director or owner of the business?"', 'choice',
   '[{"value":"yes","label":"Yes"},{"value":"no","label":"No"}]', 'rep_director', 'choice', true, null, '{}', '{}', null),
  ('business_rep_call', 6, 'id_tail', 'ID number ending', 'Ask: "Please read me the last four letters or numbers of your ID number." Type them exactly.', 'text', null, 'rep_id_tail', 'tail', true, null, '{}', '{}', null),
  ('business_rep_call', 7, 'pacra_tail', 'Registration number ending', 'Ask: "Please read me the last four digits of the business registration number." Type them exactly.', 'text', null, 'pacra_tail', 'tail', true, null, '{}', '{}', 'registered'),
  ('business_rep_call', 8, 'tpin_tail', 'Tax number ending', 'Ask: "Please read me the last three digits of the business tax number (TPIN)." Type them exactly.', 'text', null, 'tpin_tail', 'tail', false, null, '{}', '{}', 'registered'),
  ('business_rep_call', 9, 'years', 'Years trading', 'Ask: "How many years has the business been trading?" Type the number.', 'number', null, 'years', 'years', false, null, '{}', '{}', null),
  ('business_rep_call', 10, 'truth', 'Confirmed it is true', 'Say: "Can you confirm that everything in the application is true, and that you are allowed to act for the business?"', 'yes_no', null, null, null, true, 'yes', '{}', '{}', null),
  ('business_rep_call', 11, 'prompted', 'Sounded prompted', 'Think about the call. Did the person sound unsure, read from paper, or seem to be told what to say by someone else?', 'yes_no', null, null, null, false, null, '{yes}', '{}', null);

-- Business interview (higher risk)
insert into public.verification_questions (script, position, key, short, prompt, kind, choices, compare, mode, critical, expect, flag_values, stop_values) values
  ('business_interview', 1, 'who', 'Who answered', 'Call the representative''s number. Who answered?', 'choice',
   '[{"value":"representative","label":"The representative"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]',
   null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}'),
  ('business_interview', 2, 'consent', 'Agreed to talk', 'Say: "This is YOUcart. We have a few more questions about the business. Do you have about ten minutes?"', 'choice',
   '[{"value":"yes","label":"Yes, can talk now"},{"value":"call_back","label":"No, asked me to call back"}]', null, null, false, null, '{}', '{call_back}'),
  ('business_interview', 3, 'name', 'Representative name', 'Ask: "Please say your full name."', 'text', null, 'rep_name', 'name', true, null, '{}', '{}'),
  ('business_interview', 4, 'owners', 'Directors named', 'Ask: "How many directors does the business have?" Type the number.', 'number', null, 'directors', 'numexact', true, null, '{}', '{}'),
  ('business_interview', 5, 'supplier', 'Names a supplier', 'Ask: "Who are your main suppliers, or where do you buy your stock? Give a name or a place."', 'text', null, null, null, false, null, '{none,no,nobody,not sure,dont know,i dont know}', '{}'),
  ('business_interview', 6, 'stock', 'Where stock is kept', 'Ask: "Where is your stock kept?"', 'choice',
   '[{"value":"shop","label":"At the shop or stall"},{"value":"home","label":"At home"},{"value":"warehouse","label":"In a store or warehouse"},{"value":"supplier","label":"With the supplier"}]', null, null, false, null, '{supplier}', '{}'),
  ('business_interview', 7, 'fault', 'If an item is faulty', 'Ask: "A buyer says an item is faulty. What do you do?"', 'choice',
   '[{"value":"refund","label":"Refund the buyer"},{"value":"replace","label":"Replace or repair it"},{"value":"argue","label":"Argue it was not faulty"},{"value":"refuse","label":"Refuse or ignore the buyer"}]', null, null, false, null, '{refuse}', '{}'),
  ('business_interview', 8, 'banned_aware', 'Knows banned items', 'Ask: "Do you know that stolen, counterfeit, or illegal items are not allowed?"', 'yes_no', null, null, null, true, 'yes', '{}', '{}'),
  ('business_interview', 9, 'prompted', 'Sounded prompted', 'Think about the call. Did the person sound unsure, read from paper, or seem to be told what to say by someone else?', 'yes_no', null, null, null, false, null, '{yes}', '{}');

-- Business documents
insert into public.verification_questions (script, position, key, short, prompt, kind, compare, mode, critical, expect, flag_values, check_type, needs_doc, applies_if) values
  ('business_docs', 1, 'cert_name', 'Company name on the registry certificate', 'Open the PACRA certificate. Type the company name exactly as printed.', 'text', 'legal_name', 'name', true, null, '{}', 'registry_lookup', '{pacra_certificate}', 'registered'),
  ('business_docs', 2, 'cert_number', 'Registration number on the certificate', 'Type the registration number printed on the PACRA certificate.', 'text', 'pacra', 'alnum', true, null, '{}', 'registry_lookup', '{pacra_certificate}', 'registered'),
  ('business_docs', 3, 'tpin_number', 'Tax number on the certificate', 'Open the TPIN certificate. Type the TPIN printed on it.', 'text', 'tpin', 'alnum', true, null, '{}', 'tpin_check', '{tpin_certificate}', 'registered'),
  ('business_docs', 4, 'tpin_name', 'Name on the tax certificate', 'Type the taxpayer name printed on the TPIN certificate.', 'text', 'legal_name', 'name', true, null, '{}', 'tpin_check', '{tpin_certificate}', 'registered'),
  ('business_docs', 5, 'authority', 'Representative is authorised', 'Open the authority letter or registry record. Does it show that {rep} may act for {business}?', 'yes_no', null, null, true, 'yes', '{}', 'authority_confirmed', '{authority_letter,pacra_certificate,director_id,selfie_with_id}', null),
  ('business_docs', 6, 'address_seen', 'Address on the documents', 'Type the street, area or town printed for the business on the registry document or premises photo.', 'text', 'address', 'overlap', false, null, '{}', 'address_check', '{pacra_certificate,premises_evidence}', 'registered'),
  ('business_docs', 7, 'directors', 'Directors listed', 'Count the directors listed on the registry document. Type the number.', 'number', 'directors', 'numexact', true, null, '{}', 'ownership_review', '{pacra_certificate,ownership_evidence}', 'registered'),
  ('business_docs', 8, 'shares', 'Shares add up', 'Do the ownership shares shown add up to 100 percent?', 'yes_no', null, null, true, 'yes', '{}', 'ownership_review', '{pacra_certificate,ownership_evidence}', 'registered'),
  ('business_docs', 9, 'permit_expiry', 'Permit expiry date', 'Open the permit or licence. Type its expiry date as year-month-day (for example 2027-03-31).', 'date', null, 'notexpired', true, null, '{}', 'permit_check', '{permit}', 'permits'),
  ('business_docs', 10, 'trade_seen', 'Real trading seen', 'Open the premises or product photos. Do they show real, ongoing trading: stock, a stall or a shop?', 'yes_no', null, null, true, 'yes', '{}', 'trading_activity', '{premises_evidence}', 'informal'),
  ('business_docs', 11, 'place_seen', 'Place of trading', 'Type the market, street or area shown or written on the photos or documents.', 'text', 'trading_place', 'overlap', false, null, '{}', 'address_check', '{premises_evidence}', 'informal');

-- Listing review (moderators)
insert into public.verification_questions (script, position, key, short, prompt, help, kind, choices, compare, mode, critical, expect, flag_values, reason_code) values
  ('listing_review', 1, 'photos', 'Photos', 'Open every photo. Does every photo show the item named "{title}"?', 'If any photo shows something else, answer No.', 'yes_no', null, null, null, true, 'yes', '{}', 'title_mismatch'),
  ('listing_review', 2, 'own_photos', 'Photos look like the seller''s own', 'Do the photos look taken by the seller of the real item, and not a catalogue picture, a screenshot, or a photo with another site''s watermark?', null, 'yes_no', null, null, null, true, 'yes', '{}', 'fake_photo'),
  ('listing_review', 3, 'category', 'Category', 'Look at the item in the photos. Which group does it belong to?', 'Do not guess from the title. Choose what the photos show.', 'category', null, 'category', 'in_list', true, null, '{}', 'wrong_category'),
  ('listing_review', 4, 'condition', 'Condition', 'What condition do the photos show?', null, 'choice',
   '[{"value":"new","label":"New, unused"},{"value":"used_like_new","label":"Used, like new"},{"value":"used_good","label":"Used, good"},{"value":"used_fair","label":"Used, fair or worn"}]', 'condition', 'cond1', false, null, '{}', 'title_mismatch'),
  ('listing_review', 5, 'price', 'Price', 'The asking price is {price}. For this item and condition, is that:', null, 'choice',
   '[{"value":"far_too_low","label":"Far too low (suspicious)"},{"value":"low","label":"A bit low"},{"value":"fair","label":"Fair"},{"value":"high","label":"A bit high"},{"value":"far_too_high","label":"Far too high"}]', null, null, false, null, '{far_too_low,far_too_high}', 'price_unrealistic'),
  ('listing_review', 6, 'contact', 'Contact details in the words', 'Read the title and description. Is there a phone number, e-mail, link or messaging app (like WhatsApp) that takes the buyer away from YOUcart?', 'The system also searches the words. Say Yes if you see anything.', 'yes_no', null, 'contact_found', 'detect', true, null, '{yes}', 'contact_in_text'),
  ('listing_review', 7, 'banned', 'Banned or restricted item', 'Is this item, or anything in the photos or words, banned or restricted (weapons, drugs, stolen goods, counterfeit, adult items, live animals)?', 'The system also searches the words for banned terms. Say Yes if you see anything.', 'yes_no', null, 'banned_found', 'detect', true, null, '{yes}', 'prohibited_item'),
  ('listing_review', 8, 'people', 'Personal details in photos', 'Do any photos show a person''s face, an ID card, a bank card or other personal papers?', null, 'yes_no', null, null, null, false, null, '{yes}', 'other_changes');

insert into public.verification_questions (script, position, key, short, prompt, kind, choices, compare, mode, critical, expect, flag_values, stop_values, reason_code) values
  ('listing_seller_call', 1, 'who', 'Who answered', 'Call the seller. Who answered?', 'choice',
   '[{"value":"seller","label":"The seller"},{"value":"someone_else","label":"Someone else"},{"value":"no_answer","label":"No answer or voicemail"},{"value":"wrong_number","label":"Wrong number"}]', null, null, false, null, '{}', '{someone_else,no_answer,wrong_number}', null),
  ('listing_seller_call', 2, 'has_item', 'Has the item', 'Ask: "Do you have the item with you right now?"', 'yes_no', null, null, null, true, 'yes', '{}', '{}', 'proof_missing'),
  ('listing_seller_call', 3, 'where_from', 'Where it came from', 'Ask: "Where did you get this item?"', 'choice',
   '[{"value":"owned","label":"I bought it and have used it"},{"value":"stock","label":"New stock I resell"},{"value":"made","label":"I made it"},{"value":"gift","label":"A gift or inherited"},{"value":"other","label":"Cannot say or something else"}]', null, null, false, null, '{other}', '{}', 'proof_missing'),
  ('listing_seller_call', 4, 'identify', 'Can describe it', 'Ask: "Tell me one detail that is not visible in the photos, like the colour of the back, a mark, or the model number." Does the answer fit the photos?', 'yes_no', null, null, null, true, 'yes', '{}', '{}', 'fake_photo'),
  ('listing_seller_call', 5, 'meet', 'Willing to show proof', 'Ask: "Can you send a photo of the item next to a paper with today''s date written on it?"', 'yes_no', null, null, null, false, 'yes', '{}', '{}', 'proof_missing');

-- The fixed requests support can send to an applicant (no free-typed questions)
insert into public.verification_request_templates (key, subject_type, position, text, document_kinds) values
  ('id_clear', 'seller_application', 1, 'Please send a clearer photo of your ID. All four corners, your name and your ID number must be easy to read.', '{id_front}'),
  ('passport_page', 'seller_application', 2, 'Please send a clear photo of the page of your passport that has your photo and details.', '{passport_page}'),
  ('selfie_again', 'seller_application', 3, 'Please send a new selfie holding your ID next to your face. Your face and the ID must both be clear.', '{selfie_with_id}'),
  ('proof_address', 'seller_application', 4, 'Please send a clearer proof of address showing your name and address, dated in the last 3 months.', '{proof_of_address}'),
  ('sourcing', 'seller_application', 5, 'Please send evidence of where you get your items, such as a receipt, a supplier invoice or a photo of your stock.', '{sourcing_evidence}'),
  ('products', 'seller_application', 6, 'Please send photos of some of the items you plan to sell.', '{product_evidence}'),
  ('explain', 'seller_application', 7, 'Please explain the difference between what you wrote in your application and your documents, using the reply box.', '{}'),
  ('pacra', 'business_application', 1, 'Please send a clear copy of your PACRA certificate.', '{pacra_certificate}'),
  ('tpin', 'business_application', 2, 'Please send a clear copy of your TPIN certificate.', '{tpin_certificate}'),
  ('authority', 'business_application', 3, 'Please send a signed letter showing that the representative may act for the business.', '{authority_letter}'),
  ('directors', 'business_application', 4, 'Please send a clear ID photo for each director.', '{director_id}'),
  ('premises', 'business_application', 5, 'Please send photos of the premises or stall, with the shop name or stock visible.', '{premises_evidence}'),
  ('permit', 'business_application', 6, 'Please send a copy of your permit or licence.', '{permit}'),
  ('ownership', 'business_application', 7, 'Please send documents showing who owns the business and their shares.', '{ownership_evidence}'),
  ('explain_b', 'business_application', 8, 'Please explain the difference between what you wrote in your application and your documents, using the reply box.', '{}');

-- ---------------------------------------------------------------------------
-- 4. Helpers used by the steps
-- ---------------------------------------------------------------------------

create function public.verification_guided_on() returns boolean
language sql stable security definer set search_path = ''
as $$ select public.setting_numeric('verification.require_scripts', 1) = 1 $$;
revoke all on function public.verification_guided_on() from public, anon, authenticated;

-- Who may run which step on which subject. Raises with a plain message if not allowed.
create function public.verification_step_check(p_script text, p_subject uuid) returns public.verification_scripts
language plpgsql security definer set search_path = ''
as $$
declare
  sc public.verification_scripts;
  uid uuid := (select auth.uid());
  sa public.seller_applications;
  ba public.business_applications;
  l public.listings;
begin
  select * into sc from public.verification_scripts where script = p_script;
  if not found then
    raise exception 'Unknown step.' using errcode = 'invalid_parameter_value';
  end if;
  if sc.subject_type = 'listing' then
    if not public.has_staff_role('moderator') then
      raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
    end if;
    select * into l from public.listings where id = p_subject;
    if not found then raise exception 'Listing not found.' using errcode = 'no_data_found'; end if;
    if l.seller_id = uid then raise exception 'You cannot review your own listing.' using errcode = 'insufficient_privilege'; end if;
    if l.status <> 'active' or l.moderation_status <> 'pending' then
      raise exception 'This listing is not waiting for review.' using errcode = 'check_violation';
    end if;
    return sc;
  end if;
  perform public.verification_need_support();
  if sc.subject_type = 'seller_application' then
    select * into sa from public.seller_applications where id = p_subject;
    if not found then raise exception 'Application not found.' using errcode = 'no_data_found'; end if;
    perform public.seller_need_not_own(sa);
    if sa.status <> 'under_review' or sa.assigned_to is distinct from uid then
      raise exception 'Claim the application first.' using errcode = 'check_violation';
    end if;
    if p_script = 'seller_interview' and not (sa.risk_level = 'high' or sa.escalated) then
      raise exception 'The interview is only for higher-risk applications.' using errcode = 'check_violation';
    end if;
  else
    select * into ba from public.business_applications where id = p_subject;
    if not found then raise exception 'Application not found.' using errcode = 'no_data_found'; end if;
    perform public.business_need_not_own(ba);
    if ba.status <> 'under_review' or ba.assigned_to is distinct from uid then
      raise exception 'Claim the application first.' using errcode = 'check_violation';
    end if;
    if p_script = 'business_line_call' and ba.route <> 'registered' then
      raise exception 'Only registered businesses have a business line to call.' using errcode = 'check_violation';
    end if;
    if p_script = 'business_interview' and not (ba.risk_level = 'high' or ba.escalated) then
      raise exception 'The interview is only for higher-risk applications.' using errcode = 'check_violation';
    end if;
  end if;
  return sc;
end;
$$;
revoke all on function public.verification_step_check(text, uuid) from public, anon, authenticated;

-- The questions that apply to this session, in order, with the officer's answers so far (never the expected answers).
create function public.verification_session_plan(p_session uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  s public.verification_sessions;
begin
  select * into s from public.verification_sessions where id = p_session;
  if not found then return '[]'::jsonb; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'key', q.key, 'short', q.short, 'position', q.position,
      'prompt', public.verification_render(s.subject_type, s.subject_id, q.prompt), 'help', q.help, 'kind', q.kind,
      'choices', case when q.kind = 'category' then (select coalesce(jsonb_agg(jsonb_build_object('value', c.slug, 'label', c.name) order by c.sort_order, c.name), '[]'::jsonb)
                                                      from public.categories c where c.parent_id is null and c.is_active)
                      else q.choices end,
      'needs_doc', q.needs_doc, 'answered', a.id is not null) order by q.position)
    from public.verification_questions q
    left join public.verification_session_answers a on a.session_id = s.id and a.question_id = q.id
    where q.script = s.script and public.verification_applies(s.subject_type, s.subject_id, q.applies_if)
  ), '[]'::jsonb);
end;
$$;
revoke all on function public.verification_session_plan(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 5. Start, answer, finish
-- ---------------------------------------------------------------------------

create function public.verification_session_start(p_script text, p_subject uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  sc public.verification_scripts;
  s public.verification_sessions;
  failed_by_me integer;
  tries integer;
begin
  sc := public.verification_step_check(p_script, p_subject);
  perform public.enforce_rate_limit('verification_session_start', 60, 60);

  update public.verification_sessions set status = 'abandoned'
   where officer_id = uid and status = 'open' and script = p_script and subject_id = p_subject
     and started_at < clock_timestamp() - interval '2 hours';

  select * into s from public.verification_sessions
   where officer_id = uid and status = 'open' and script = p_script and subject_id = p_subject limit 1;
  if not found then
    -- A failed step cannot be quietly redone by the same officer until the answers fit.
    select count(*) into failed_by_me from public.verification_sessions x
     where x.officer_id = uid and x.script = p_script and x.subject_id = p_subject and x.status = 'finished'
       and (x.outcome = 'failed' or (x.outcome = 'inconclusive' and x.has_mismatch));
    if failed_by_me > 0 then
      raise exception 'This step did not pass. A different officer must repeat it.' using errcode = 'check_violation';
    end if;
    select count(*) into tries from public.verification_sessions x
     where x.script = p_script and x.subject_id = p_subject and x.status = 'finished';
    if tries >= 6 then
      raise exception 'This step has been tried 6 times. Escalate the application instead.' using errcode = 'check_violation';
    end if;
    insert into public.verification_sessions (script, subject_type, subject_id, officer_id)
    values (p_script, sc.subject_type, p_subject, uid) returning * into s;
  end if;

  return jsonb_build_object('session', s.id, 'script', sc.script, 'title', sc.title, 'intro', sc.intro,
                            'min_seconds', sc.min_seconds, 'started_at', s.started_at, 'questions', public.verification_session_plan(s.id));
end;
$$;

create function public.verification_session_get(p_session uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  s public.verification_sessions;
  sc public.verification_scripts;
begin
  select * into s from public.verification_sessions where id = p_session and officer_id = (select auth.uid());
  if not found then raise exception 'Step not found.' using errcode = 'no_data_found'; end if;
  select * into sc from public.verification_scripts where script = s.script;
  return jsonb_build_object('session', s.id, 'script', sc.script, 'title', sc.title, 'intro', sc.intro, 'min_seconds', sc.min_seconds,
                            'status', s.status, 'started_at', s.started_at, 'stopped', s.stop_value is not null,
                            'questions', public.verification_session_plan(s.id));
end;
$$;

create function public.verification_session_answer(p_session uuid, p_key text, p_answer text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  s public.verification_sessions;
  q public.verification_questions;
  nextq public.verification_questions;
  ans text := btrim(coalesce(p_answer, ''));
  exp text;
  res text := 'ok';
  ok boolean := true;
  stopping boolean;
  missing text[];
begin
  select * into s from public.verification_sessions where id = p_session and officer_id = uid for update;
  if not found then raise exception 'Step not found.' using errcode = 'no_data_found'; end if;
  if s.status <> 'open' then raise exception 'This step is finished.' using errcode = 'check_violation'; end if;
  perform public.verification_step_check(s.script, s.subject_id);

  select * into q from public.verification_questions where script = s.script and key = p_key;
  if not found then raise exception 'That question is not part of this step.' using errcode = 'check_violation'; end if;
  if not public.verification_applies(s.subject_type, s.subject_id, q.applies_if) then
    raise exception 'That question does not apply here.' using errcode = 'check_violation';
  end if;
  if s.stop_value is not null then raise exception 'This step has ended. Finish it.' using errcode = 'check_violation'; end if;

  -- Questions are asked in order, one at a time, never skipped and never changed.
  select x.* into nextq from public.verification_questions x
   where x.script = s.script and public.verification_applies(s.subject_type, s.subject_id, x.applies_if)
     and not exists (select 1 from public.verification_session_answers a where a.session_id = s.id and a.question_id = x.id)
   order by x.position limit 1;
  if nextq.id is null then raise exception 'Every question is answered. Finish the step.' using errcode = 'check_violation'; end if;
  if nextq.id <> q.id then raise exception 'Ask the questions in order. The next one is: %.', nextq.short using errcode = 'check_violation'; end if;

  -- Check the answer is in the right shape.
  if q.kind = 'yes_no' then ok := ans in ('yes', 'no');
  elsif q.kind = 'choice' then ok := exists (select 1 from jsonb_array_elements(q.choices) c where c ->> 'value' = ans);
  elsif q.kind = 'category' then ok := exists (select 1 from public.categories c where c.parent_id is null and c.is_active and c.slug = ans);
  elsif q.kind = 'number' then ok := ans ~ '^[0-9]{1,7}(\.[0-9]{1,2})?$';
  elsif q.kind = 'date' then
    ok := ans ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$';
    if ok then
      begin
        ok := ans::date between date '1990-01-01' and (current_date + 3650);
      exception when others then ok := false;
      end;
    end if;
  else ok := char_length(ans) between 2 and 300;
  end if;
  if not ok then raise exception 'Enter the answer in the form shown.' using errcode = 'check_violation'; end if;

  -- The officer must really have opened the documents before typing what is on them.
  if array_length(q.needs_doc, 1) > 0 then
    if not exists (select 1 from public.audit_logs g
                    where g.actor_id = uid and g.action = 'document.viewed' and g.created_at > clock_timestamp() - interval '8 hours'
                      and g.metadata ->> 'subject_id' = s.subject_id::text and g.metadata ->> 'kind' = any (q.needs_doc)) then
      missing := q.needs_doc;
      raise exception 'Open the document first (%). Opening it is recorded.', array_to_string(missing, ' or ') using errcode = 'check_violation';
    end if;
  end if;

  if q.mode is not null then
    exp := case when q.compare is not null then public.verification_expected(s.subject_type, s.subject_id, q.compare) end;
    if exp is null and q.mode not in ('recent', 'notexpired') then
      res := 'flag';
    elsif not public.verification_matches(q.mode, ans, exp) then
      res := 'mismatch';
    end if;
  elsif q.expect is not null and ans <> q.expect then
    res := 'mismatch';
  end if;
  if res = 'ok' and (ans = any (q.flag_values) or public.zm_norm(ans) = any (q.flag_values)) then
    res := 'flag';
  end if;

  insert into public.verification_session_answers (session_id, question_id, answer, result) values (s.id, q.id, ans, res);

  stopping := ans = any (q.stop_values);
  if stopping then
    update public.verification_sessions set stop_value = ans where id = s.id;
  end if;

  select x.key into p_key from public.verification_questions x
   where x.script = s.script and public.verification_applies(s.subject_type, s.subject_id, x.applies_if)
     and not exists (select 1 from public.verification_session_answers a where a.session_id = s.id and a.question_id = x.id)
   order by x.position limit 1;
  return jsonb_build_object('next', case when stopping then null else p_key end, 'stopped', stopping);
end;
$$;

create function public.verification_outcome_rank(p text) returns integer language sql immutable set search_path = ''
as $$ select case p when 'passed' then 0 when 'inconclusive' then 1 when 'failed' then 2 else 0 end $$;

create function public.verification_session_finish(p_session uuid, p_claim text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
#variable_conflict use_variable
declare
  uid uuid := (select auth.uid());
  s public.verification_sessions;
  sc public.verification_scripts;
  secs integer;
  fast integer;
  gap numeric := public.setting_numeric('verification.min_answer_gap_seconds', 2);
  computed text := 'passed';
  final text;
  reasons text[] := '{}';
  has_mm boolean := false;
  unanswered integer;
  conflict boolean := false;
  repeated integer;
  sugg text;
  r record;
  g record;
  summary text;
  mapped text;
  person uuid;
  link text;
  answer_json jsonb;
  num text;
  grp text;
begin
  select * into s from public.verification_sessions where id = p_session and officer_id = uid for update;
  if not found then raise exception 'Step not found.' using errcode = 'no_data_found'; end if;
  if s.status <> 'open' then raise exception 'This step is already finished.' using errcode = 'check_violation'; end if;
  sc := public.verification_step_check(s.script, s.subject_id);
  if p_claim is null or p_claim not in ('passed', 'failed', 'inconclusive') then
    raise exception 'Say how you think it went: passed, failed or not sure.' using errcode = 'check_violation';
  end if;

  select count(*) into unanswered from public.verification_questions q
   where q.script = s.script and public.verification_applies(s.subject_type, s.subject_id, q.applies_if)
     and not exists (select 1 from public.verification_session_answers a where a.session_id = s.id and a.question_id = q.id);
  if s.stop_value is null and unanswered > 0 then
    raise exception 'Ask every question first. % left.', unanswered using errcode = 'check_violation';
  end if;

  secs := greatest(extract(epoch from (clock_timestamp() - s.started_at))::integer, 0);

  if s.stop_value is not null then
    -- The call did not reach the person, or they asked to be called back.
    computed := case when s.stop_value = 'call_back' then 'inconclusive' else 'not_reached' end;
    reasons := array[case s.stop_value when 'call_back' then 'The person asked to be called back.' when 'no_answer' then 'Nobody answered.'
                      when 'wrong_number' then 'It was the wrong number.' else 'Someone else answered.' end];
  else
    for r in select q.short, q.critical, q.reason_code, a.result from public.verification_session_answers a
             join public.verification_questions q on q.id = a.question_id where a.session_id = s.id order by q.position loop
      if r.result = 'mismatch' then
        has_mm := true;
        reasons := reasons || (r.short || ' did not match' || case when s.subject_type = 'listing' then ' the listing.' else ' the application.' end);
        sugg := coalesce(sugg, r.reason_code);
        if r.critical then computed := 'failed'; elsif computed <> 'failed' then computed := 'inconclusive'; end if;
      elsif r.result = 'flag' then
        reasons := reasons || (r.short || ' needs a closer look.');
        sugg := coalesce(sugg, r.reason_code);
        if computed = 'passed' then computed := 'inconclusive'; end if;
      end if;
    end loop;

    -- Done suspiciously fast: the whole step, or several answers typed within a couple of seconds.
    select count(*) into fast from (
      select a.answered_at - coalesce(lag(a.answered_at) over (order by a.id), s.started_at) as d
        from public.verification_session_answers a where a.session_id = s.id) t
     where extract(epoch from t.d) < gap;
    if secs < sc.min_seconds then
      reasons := reasons || ('Finished in ' || secs || ' seconds. This step normally takes at least ' || sc.min_seconds || '.');
      if computed = 'passed' then computed := 'inconclusive'; end if;
    elsif fast >= 3 then
      reasons := array_append(reasons, 'Several answers were entered almost instantly.');
      if computed = 'passed' then computed := 'inconclusive'; end if;
    end if;

    -- The same typed answer reused on other applications by the same officer.
    select count(*) into repeated from (
      select 1 from public.verification_session_answers a
        join public.verification_questions q on q.id = a.question_id and q.kind = 'text' and q.compare is null
        join public.verification_session_answers b on b.question_id = a.question_id and b.session_id <> a.session_id
             and public.zm_norm(b.answer) = public.zm_norm(a.answer)
        join public.verification_sessions bs on bs.id = b.session_id and bs.officer_id = uid and bs.subject_id <> s.subject_id
             and bs.started_at > clock_timestamp() - interval '24 hours'
       where a.session_id = s.id group by q.id having count(distinct bs.subject_id) >= 3) z;
    if repeated > 0 then
      reasons := array_append(reasons, 'The same typed answer was used on several other applications.');
      if computed = 'passed' then computed := 'inconclusive'; end if;
    end if;
  end if;

  final := case when computed = 'not_reached' then 'not_reached'
                when public.verification_outcome_rank(p_claim) > public.verification_outcome_rank(computed) then p_claim
                else computed end;
  -- The officer said it went better than the answers show: keep both, tell the tech admins.
  conflict := computed <> 'not_reached' and public.verification_outcome_rank(p_claim) < public.verification_outcome_rank(computed);
  if conflict then
    reasons := array_append(reasons, 'You said it passed, but the answers did not agree. This has been recorded and reported.');
  end if;

  update public.verification_sessions
     set status = 'finished', finished_at = clock_timestamp(), duration_seconds = secs, outcome = final, computed_outcome = computed,
         claimed_outcome = p_claim, conflict = conflict, reasons = reasons, has_mismatch = has_mm, suggested_reason = sugg
   where id = s.id;

  -- Write the result where the approval rules already look for it.
  perform set_config('zm.guided', 'on', true);
  if s.script in ('seller_call', 'business_line_call', 'business_rep_call', 'listing_seller_call') and s.subject_type <> 'listing' then
    num := public.verification_number_for(s.subject_type, s.subject_id, sc.role);
    if num is null then
      perform set_config('zm.guided', 'off', true);
      raise exception 'There is no saved number to call for this person yet.' using errcode = 'check_violation';
    end if;
    mapped := case when final = 'passed' then 'identity_confirmed' when final = 'failed' then 'identity_not_confirmed'
                   when final = 'inconclusive' then 'follow_up_required'
                   when s.stop_value = 'no_answer' then 'unreachable' else 'belongs_to_another' end;
    insert into public.verification_contact_checks (subject_type, subject_id, contact_role, number_contacted, outcome, notes, officer_id)
    values (s.subject_type, s.subject_id, sc.role, num, mapped,
            left('Guided call. Result: ' || final || '. ' || array_to_string(reasons, ' '), 1000), uid);
  elsif s.script in ('seller_interview', 'business_interview') and final <> 'not_reached' then
    select coalesce(jsonb_agg(jsonb_build_object('q', public.verification_render(s.subject_type, s.subject_id, q.prompt), 'a', a.answer) order by q.position), '[]')
      into answer_json
      from public.verification_session_answers a join public.verification_questions q on q.id = a.question_id where a.session_id = s.id;
    insert into public.verification_interviews (subject_type, subject_id, conducted_by, channel, outcome, answers, notes)
    values (s.subject_type, s.subject_id, uid, 'phone', final, answer_json, left('Guided interview. ' || array_to_string(reasons, ' '), 2000));
  elsif s.script in ('seller_docs', 'business_docs') then
    for g in select q.check_type,
                    case when bool_or(a.result = 'mismatch' and q.critical) then 'failed'
                         when bool_or(a.result <> 'ok') then 'inconclusive' else 'passed' end as result,
                    string_agg(case when a.result <> 'ok' then q.short end, ', ') as bad
               from public.verification_session_answers a join public.verification_questions q on q.id = a.question_id
              where a.session_id = s.id group by q.check_type loop
      -- The step as a whole can still hold a check back (too fast, or a conflict with what the officer claimed).
      summary := case when g.result = 'passed' then 'Guided check: everything typed matched the application.'
                      else 'Guided check: ' || g.bad || ' did not match or needs a closer look.' end;
      grp := g.result;
      if final <> 'passed' and grp = 'passed' then
        grp := 'inconclusive'; summary := 'Guided check: the step as a whole did not pass. ' || array_to_string(reasons, ' ');
      end if;
      if s.subject_type = 'seller_application' then
        insert into public.seller_application_checks (application_id, check_type, result, notes, checked_by)
        values (s.subject_id, g.check_type, grp, left(summary, 1000), uid);
      else
        insert into public.business_application_checks (application_id, check_type, result, notes, checked_by)
        values (s.subject_id, g.check_type, grp, left(summary, 1000), uid);
      end if;
    end loop;
  end if;
  perform set_config('zm.guided', 'off', true);

  if s.subject_type <> 'listing' then
    perform public.verification_log(s.subject_type, s.subject_id,
      case s.subject_type when 'seller_application' then (select a.user_id from public.seller_applications a where a.id = s.subject_id)
                          else (select a.user_id from public.business_applications a where a.id = s.subject_id) end,
      'guided_step', null, null, s.script || ': ' || final, false);
  end if;
  perform public.write_audit('verification.guided_step', s.subject_type, s.subject_id::text,
    jsonb_build_object('script', s.script, 'outcome', final, 'computed', computed, 'claimed', p_claim, 'conflict', conflict, 'session', s.id));

  if conflict then
    link := case s.subject_type when 'seller_application' then '/trust/seller-application/' || s.subject_id
                                when 'business_application' then '/trust/business-application/' || s.subject_id else '/admin/listings' end;
    for person in select ar.user_id from public.admin_roles ar where ar.role = 'tech_admin' and ar.user_id <> uid loop
      perform public.notify(person, 'staff', 'verification.conflict', 'A check did not match what the officer recorded',
        sc.title || ': the officer said it passed, but the answers did not agree. It was recorded as ' || final || '.', link, 'conflict:' || s.id || ':' || person);
    end loop;
  end if;

  return jsonb_build_object('outcome', final, 'computed', computed, 'conflict', conflict, 'reasons', to_jsonb(reasons), 'suggested_reason', sugg);
exception when others then
  perform set_config('zm.guided', 'off', true);
  raise;
end;
$$;

-- What is available on an application or listing, and how each step went.
create function public.verification_guided_overview(p_subject_type text, p_subject uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if p_subject_type = 'listing' then
    if not public.has_staff_role('moderator') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  else
    perform public.verification_need_support();
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'script', sc.script, 'title', sc.title, 'role', sc.role,
      'status', case when ls.id is null then 'not_done' else ls.outcome end,
      'open_session', (select o.id from public.verification_sessions o where o.script = sc.script and o.subject_id = p_subject
                         and o.officer_id = uid and o.status = 'open' limit 1),
      'by_me', ls.officer_id = uid, 'at', ls.finished_at, 'reasons', ls.reasons, 'suggested_reason', ls.suggested_reason, 'conflict', coalesce(ls.conflict, false)
    ) order by sc.script)
    from public.verification_scripts sc
    left join lateral (select x.* from public.verification_sessions x where x.script = sc.script and x.subject_id = p_subject and x.status = 'finished'
                        order by x.finished_at desc limit 1) ls on true
    where sc.subject_type = p_subject_type
      and (sc.script <> 'seller_interview' or exists (select 1 from public.seller_applications a where a.id = p_subject and (a.risk_level = 'high' or a.escalated)))
      and (sc.script <> 'business_interview' or exists (select 1 from public.business_applications a where a.id = p_subject and (a.risk_level = 'high' or a.escalated)))
      and (sc.script <> 'business_line_call' or exists (select 1 from public.business_applications a where a.id = p_subject and a.route = 'registered'))
  ), '[]'::jsonb);
end;
$$;

create function public.verification_request_options(p_subject_type text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.verification_need_support();
  return coalesce((select jsonb_agg(jsonb_build_object('key', t.key, 'text', t.text, 'kinds', t.document_kinds) order by t.position)
                     from public.verification_request_templates t where t.subject_type = p_subject_type), '[]'::jsonb);
end;
$$;

-- Tech admins: steps where the officer's claim and the answers disagreed, or that failed.
create function public.verification_conflicts(p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'title', sc.title, 'subject_type', s.subject_type, 'subject_id', s.subject_id,
             'officer', p.display_name, 'at', s.finished_at, 'outcome', s.outcome, 'claimed', s.claimed_outcome, 'conflict', s.conflict,
             'reasons', s.reasons) order by s.finished_at desc)
    from (select * from public.verification_sessions x where x.status = 'finished' and (x.conflict or x.outcome = 'failed')
           order by x.finished_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) s
    join public.verification_scripts sc on sc.script = s.script
    join public.profiles p on p.id = s.officer_id
  ), '[]'::jsonb);
end;
$$;

grant execute on function public.verification_session_start(text, uuid), public.verification_session_get(uuid),
  public.verification_session_answer(uuid, text, text), public.verification_session_finish(uuid, text),
  public.verification_guided_overview(text, uuid), public.verification_request_options(text), public.verification_conflicts(integer)
  to authenticated;
revoke all on function public.verification_session_start(text, uuid), public.verification_session_get(uuid),
  public.verification_session_answer(uuid, text, text), public.verification_session_finish(uuid, text),
  public.verification_guided_overview(text, uuid), public.verification_request_options(text), public.verification_conflicts(integer)
  from public, anon;
revoke all on function public.verification_step_check(text, uuid), public.verification_outcome_rank(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. Direct recording is refused
-- ---------------------------------------------------------------------------

create function public.verification_guided_only() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if public.verification_guided_on() and coalesce(current_setting('zm.guided', true), '') <> 'on' then
    raise exception 'Use the guided steps. The system gives you the questions to ask and works out the result.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
revoke all on function public.verification_guided_only() from public, anon, authenticated;

create trigger verification_contact_checks_guided before insert on public.verification_contact_checks
  for each row execute function public.verification_guided_only();
create trigger seller_application_checks_guided before insert on public.seller_application_checks
  for each row execute function public.verification_guided_only();
create trigger business_application_checks_guided before insert on public.business_application_checks
  for each row execute function public.verification_guided_only();
create trigger verification_interviews_guided before insert on public.verification_interviews
  for each row execute function public.verification_guided_only();

-- Requests to applicants must be one of the fixed requests (optionally with a short detail in brackets).
create function public.verification_request_fixed() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.verification_guided_on() then return new; end if;
  if not exists (select 1 from public.verification_request_templates t
                  where t.subject_type = new.subject_type
                    and (new.message = t.text or (left(new.message, char_length(t.text) + 2) = t.text || ' (' and right(new.message, 1) = ')'
                                                  and char_length(new.message) <= char_length(t.text) + 130))) then
    raise exception 'Choose one of the standard requests. Staff cannot type their own questions.' using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
revoke all on function public.verification_request_fixed() from public, anon, authenticated;
create trigger verification_requests_fixed before insert on public.verification_requests
  for each row execute function public.verification_request_fixed();

-- A listing can only be approved by a moderator after a guided review that passed, finished after the seller's last edit.
-- A seller call for the listing that failed also blocks approval.
create function public.listing_approval_needs_guided_review() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if new.moderation_status = 'approved' and old.moderation_status is distinct from 'approved'
     and uid is not null and uid <> new.seller_id and public.verification_guided_on() and public.has_staff_role('moderator') then
    if not exists (select 1 from public.verification_sessions s
                    where s.script = 'listing_review' and s.subject_id = new.id and s.officer_id = uid and s.status = 'finished'
                      and s.outcome = 'passed' and s.finished_at > old.updated_at and s.finished_at > clock_timestamp() - interval '2 hours') then
      raise exception 'Complete the guided review first. It must pass before a listing can be approved.' using errcode = 'check_violation';
    end if;
    if (select x.outcome from public.verification_sessions x where x.script = 'listing_seller_call' and x.subject_id = new.id and x.status = 'finished'
         order by x.finished_at desc limit 1) in ('failed', 'inconclusive') then
      raise exception 'The call to the seller did not pass. Ask for changes or turn the listing down.' using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.listing_approval_needs_guided_review() from public, anon, authenticated;
create trigger listings_guided_approval before update of moderation_status on public.listings
  for each row execute function public.listing_approval_needs_guided_review();
