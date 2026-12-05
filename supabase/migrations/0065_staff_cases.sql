-- Staff cases: staff can start a conversation with a user about a specific listing, seller, business, order or report,
-- and users can raise a complaint about one of those. It extends the help desk tickets (0014) instead of building a second system.
--
-- Rules that matter:
--   * Staff start a case only about something specific (never "just a message"), so there is always a reason and a record.
--   * The user sees the team as "YOUcart", never a staff member's name. Staff messages cannot be edited or deleted by anyone.
--   * A complaint stays between the complainant and staff. The other person is contacted only when staff open a separate case,
--     and that case never shows who complained (the link between the two is internal and not readable by users).
--   * Fixed message types with a template, plus a note. A guard refuses staff messages that ask for passwords, codes or card details.
--   * Every case start, staff message and close is written to the audit log (the text stays out of the log).
--   * Moderators can work cases about listings, sellers, businesses and reports; Support and tech admins can work all of them.
--   * A case waiting for the user closes by itself when the reply-by date passes. Late follow-ups (the user replied, we did not) are counted.

insert into public.platform_settings (key, value, note) values
  ('cases.reply_days', '7', 'Days a user has to reply to a staff case before it closes by itself. Starter value.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Columns
-- ---------------------------------------------------------------------------

alter table public.support_tickets
  add column opened_by_staff uuid references public.profiles (id) on delete set null,
  add column kind text check (kind in ('question', 'need_info', 'concern', 'warning', 'decision', 'notice')),
  add column subject_type text check (subject_type in ('listing', 'seller', 'business', 'order', 'report')),
  add column subject_id uuid,
  add column subject_label text check (char_length(subject_label) <= 120),
  add column reply_by timestamptz,
  add column related_ticket uuid references public.support_tickets (id) on delete set null,
  add column awaiting_staff_since timestamptz,
  add constraint support_tickets_subject_pair check ((subject_type is null) = (subject_id is null)),
  add constraint support_tickets_staff_case_shape check (opened_by_staff is null or (kind is not null and subject_type is not null));

create index support_tickets_subject_idx on public.support_tickets (subject_type, subject_id) where subject_type is not null;
create index support_tickets_staff_open_idx on public.support_tickets (opened_by_staff) where opened_by_staff is not null;
create index support_tickets_related_idx on public.support_tickets (related_ticket) where related_ticket is not null;
create index support_tickets_awaiting_idx on public.support_tickets (awaiting_staff_since) where awaiting_staff_since is not null;

-- A user may read what the case is about and when to reply by. Who opened it, the link to another case and the
-- awaiting-staff clock stay hidden (no grant).
grant select (kind, subject_type, subject_id, subject_label, reply_by) on public.support_tickets to authenticated;

alter table public.support_tickets drop constraint support_tickets_resolution_code_check;
alter table public.support_tickets add constraint support_tickets_resolution_code_check
  check (resolution_code in ('fixed', 'explained', 'no_action', 'duplicate', 'refunded', 'not_resolvable', 'customer_withdrew', 'no_reply'));

insert into public.support_categories (key, label, hint, default_priority, sort_order, active) values
  ('from_staff', 'A message from YOUcart', 'Started by our team about something specific.', 'normal', 5, false)
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Message types and templates (staff pick one; the text is built on the server so it stays consistent)
-- ---------------------------------------------------------------------------

create table public.case_templates (
  kind text primary key check (kind in ('question', 'need_info', 'concern', 'warning', 'decision', 'notice')),
  label text not null,
  body text not null check (char_length(body) between 20 and 600),
  min_note integer not null default 0 check (min_note between 0 and 500),
  sort_order integer not null default 100
);
alter table public.case_templates enable row level security;

insert into public.case_templates (kind, label, body, min_note, sort_order) values
  ('question', 'Question', 'Our team has a question about {subject}. Please reply here when you can.', 0, 10),
  ('need_info', 'We need more information', 'To finish checking {subject} we need a little more information from you. Please see below and reply here.', 10, 20),
  ('concern', 'A concern was raised', 'A concern has been raised about {subject}. We have not decided anything yet. Please tell us your side below. We will not say who raised it.', 0, 30),
  ('warning', 'Warning', 'This is a formal warning about {subject}. The reason is below. If it happens again it may affect your listings or your account.', 20, 40),
  ('decision', 'Decision', 'We have made a decision about {subject}. The reason is below. If you disagree you can appeal from your account.', 20, 50),
  ('notice', 'Notice', 'A message from the YOUcart team about {subject}.', 10, 60);

-- ---------------------------------------------------------------------------
-- Guards and helpers
-- ---------------------------------------------------------------------------

-- Staff must never ask for passwords, codes or card details. This catches the obvious "send me your password" wording.
-- It is a guard rail, not a promise: people can still be tricked in other words, so the app also tells users what staff will never ask.
create function public.staff_text_problem(p_text text)
returns text
language sql immutable set search_path = ''
as $$
  -- "Never share your password" is advice, not a request, so negated verbs are removed before looking.
  select case
    when regexp_replace(coalesce(p_text, ''), '(never|do not|don''t|dont|must not|should not|not to)\s+(send|give|share|tell|provide|type|enter|read( out)?|reply with|confirm|text|whatsapp)', '', 'gi')
         ~* '(send|give|share|tell|provide|type|enter|read( out)?|reply with|confirm|text|whatsapp)\s+(me|us|them)?\s*(with|the|your|ur)?\s*(account\s+)?(password|passcode|pass code|pin|otp|one[- ]?time\s+(code|password|pin)|verification\s+code|security\s+code|cvv|cvc|card\s+number|secret\s+code|2fa\s+code)'
      then 'Never ask anyone for a password, PIN, code or card details.'
    else null
  end;
$$;

create function public.staff_message_guard()
returns trigger
language plpgsql set search_path = ''
as $$
declare
  problem text;
begin
  if new.author_role = 'staff' and not new.internal then
    problem := public.staff_text_problem(new.body);
    if problem is not null then
      raise exception '%', problem using errcode = 'check_violation';
    end if;
  end if;
  return new;
end;
$$;
create trigger support_messages_staff_guard before insert on public.support_messages
  for each row execute function public.staff_message_guard();

-- Awaiting-staff clock: starts when the user writes, stops when staff answer (in public).
create function public.support_message_clock()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.author_role = 'customer' then
    update public.support_tickets set awaiting_staff_since = coalesce(awaiting_staff_since, new.created_at) where id = new.ticket_id;
  elsif not new.internal then
    update public.support_tickets set awaiting_staff_since = null where id = new.ticket_id and awaiting_staff_since is not null;
  end if;
  return new;
end;
$$;
create trigger support_messages_clock after insert on public.support_messages
  for each row execute function public.support_message_clock();

-- Who may work on a case about this kind of subject. A ticket with no subject is a normal help desk ticket (support only).
create function public.case_scope(p_subject text)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select public.has_staff_role('tech_admin') or public.has_staff_role('support')
      or (public.has_staff_role('moderator') and p_subject in ('listing', 'seller', 'business', 'report'));
$$;

create function public.case_check(p_subject text)
returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.case_scope(p_subject) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
end;
$$;

create function public.case_work(p_ticket uuid, p_need_assigned boolean)
returns public.support_tickets
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t public.support_tickets;
begin
  select * into t from public.support_tickets where id = p_ticket for update;
  if not found then
    raise exception 'Case not found.' using errcode = 'no_data_found';
  end if;
  perform public.case_check(coalesce(t.subject_type, 'none'));
  if t.requester_id = uid then
    raise exception 'You cannot work on your own case. Another member of staff will.' using errcode = 'insufficient_privilege';
  end if;
  if p_need_assigned and t.assigned_to is distinct from uid and not public.has_staff_role('tech_admin') then
    raise exception 'Take this case first.' using errcode = 'insufficient_privilege';
  end if;
  return t;
end;
$$;

-- ---------------------------------------------------------------------------
-- Staff: start a case
-- ---------------------------------------------------------------------------

create function public.case_templates_list()
returns table (kind text, label text, body text, min_note integer)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support') or public.has_staff_role('moderator')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return query select t.kind, t.label, t.body, t.min_note from public.case_templates t order by t.sort_order;
end;
$$;

create function public.case_start(
  p_kind text, p_subject_type text, p_subject_id uuid, p_note text,
  p_recipient uuid default null, p_related uuid default null, p_reply_days integer default null
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  tpl public.case_templates;
  note text := btrim(coalesce(p_note, ''));
  to_user uuid;
  phrase text;
  short_label text;
  body text;
  subject_line text;
  days integer;
  deadline timestamptz;
  l public.listings;
  b public.businesses;
  o public.orders;
  r public.reports;
  new_id uuid;
  problem text;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if p_subject_type is null or p_subject_type not in ('listing', 'seller', 'business', 'order', 'report') or p_subject_id is null then
    raise exception 'A case must be about a listing, seller, business, order or report.' using errcode = 'check_violation';
  end if;
  perform public.case_check(p_subject_type);

  select * into tpl from public.case_templates where kind = p_kind;
  if not found then
    raise exception 'Choose the kind of message.' using errcode = 'check_violation';
  end if;
  if char_length(note) < tpl.min_note then
    raise exception 'Write a note of at least % characters for this kind of message.', tpl.min_note using errcode = 'check_violation';
  end if;
  if char_length(note) > 1000 then
    raise exception 'Keep the note under 1000 characters.' using errcode = 'check_violation';
  end if;
  problem := public.staff_text_problem(note);
  if problem is not null then
    raise exception '%', problem using errcode = 'check_violation';
  end if;

  if p_subject_type = 'listing' then
    select * into l from public.listings where id = p_subject_id;
    if not found then raise exception 'That listing was not found.' using errcode = 'no_data_found'; end if;
    to_user := l.seller_id;
    phrase := 'your listing "' || left(l.title, 60) || '"';
    short_label := 'your listing "' || left(l.title, 60) || '"';
  elsif p_subject_type = 'seller' then
    if not exists (select 1 from public.profiles where id = p_subject_id) then
      raise exception 'That person was not found.' using errcode = 'no_data_found';
    end if;
    to_user := p_subject_id;
    phrase := 'your seller account';
    short_label := 'your seller account';
  elsif p_subject_type = 'business' then
    select * into b from public.businesses where id = p_subject_id;
    if not found then raise exception 'That business was not found.' using errcode = 'no_data_found'; end if;
    to_user := b.owner_id;
    phrase := 'your business "' || left(b.name, 60) || '"';
    short_label := phrase;
  elsif p_subject_type = 'order' then
    select * into o from public.orders where id = p_subject_id;
    if not found then raise exception 'That order was not found.' using errcode = 'no_data_found'; end if;
    if p_recipient is null or p_recipient not in (o.buyer_id, o.seller_id) then
      raise exception 'Choose the buyer or the seller of this order.' using errcode = 'check_violation';
    end if;
    to_user := p_recipient;
    phrase := 'order ' || o.ref;
    short_label := phrase;
  else
    select * into r from public.reports where id = p_subject_id;
    if not found then raise exception 'That report was not found.' using errcode = 'no_data_found'; end if;
    -- Only the person who made the report is contacted about it. The reported person is contacted about the listing or seller.
    to_user := r.reporter_id;
    phrase := 'your report';
    short_label := 'your report';
  end if;

  if to_user = uid then
    raise exception 'You cannot open a case with yourself.' using errcode = 'check_violation';
  end if;
  if p_related is not null and not exists (select 1 from public.support_tickets where id = p_related) then
    raise exception 'The related ticket was not found.' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from public.support_tickets t
              where t.requester_id = to_user and t.subject_type = p_subject_type and t.subject_id = p_subject_id
                and t.opened_by_staff is not null and t.status not in ('resolved', 'closed')) then
    raise exception 'A case about this is already open with this person. Reply there instead.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('case_start', 30, 60);

  days := least(greatest(coalesce(p_reply_days, public.setting_numeric('cases.reply_days', 7)::integer), 2), 30);
  deadline := clock_timestamp() + make_interval(days => days);
  body := replace(tpl.body, '{subject}', phrase) || case when note <> '' then E'\n\n' || note else '' end;
  subject_line := left(tpl.label || ' about ' || short_label, 120);

  insert into public.support_tickets (
    requester_id, category, subject, description, status, priority, assigned_to, due_at, first_response_at, first_response_by,
    opened_by_staff, kind, subject_type, subject_id, subject_label, reply_by, related_ticket
  ) values (
    to_user, 'from_staff', subject_line, body, 'waiting_on_customer', 'normal', uid, deadline, now(), uid,
    uid, p_kind, p_subject_type, p_subject_id, left(short_label, 120), deadline, p_related
  ) returning id into new_id;

  insert into public.support_messages (ticket_id, author_id, author_role, body) values (new_id, uid, 'staff', body);
  perform public.support_log(new_id, 'opened_by_staff', jsonb_build_object('kind', p_kind, 'subject_type', p_subject_type));
  perform public.write_audit('case.started', 'support_ticket', new_id::text,
    jsonb_build_object('kind', p_kind, 'subject_type', p_subject_type, 'subject_id', p_subject_id, 'to', to_user));
  return new_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Staff: work a case
-- ---------------------------------------------------------------------------

create function public.case_queue(p_view text default 'all', p_limit integer default 50, p_offset integer default 0)
returns table (
  id uuid, ref text, subject text, kind text, subject_type text, subject_label text, status text, from_staff boolean,
  person_name text, started_by_name text, assigned_name text, assigned_to uuid, reply_by timestamptz, late boolean,
  created_at timestamptz, updated_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support') or public.has_staff_role('moderator')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select t.id, t.ref, t.subject, t.kind, t.subject_type, t.subject_label, t.status, (t.opened_by_staff is not null),
           rp.display_name, sp.display_name, ap.display_name, t.assigned_to, t.reply_by,
           (t.awaiting_staff_since is not null
              and t.awaiting_staff_since < now() - make_interval(hours => public.setting_numeric('support.sla_hours.' || t.priority, 24)::integer)
              and t.status in ('open', 'in_progress', 'escalated')),
           t.created_at, t.updated_at
      from public.support_tickets t
      join public.profiles rp on rp.id = t.requester_id
      left join public.profiles sp on sp.id = t.opened_by_staff
      left join public.profiles ap on ap.id = t.assigned_to
     where t.subject_type is not null
       and t.requester_id <> uid
       and public.case_scope(t.subject_type)
       and t.status not in ('resolved', 'closed')
       and (p_view = 'all'
         or (p_view = 'mine' and t.assigned_to = uid)
         or (p_view = 'unassigned' and t.assigned_to is null)
         or (p_view = 'waiting' and t.status = 'waiting_on_customer')
         or (p_view = 'late' and t.awaiting_staff_since is not null
             and t.awaiting_staff_since < now() - make_interval(hours => public.setting_numeric('support.sla_hours.' || t.priority, 24)::integer)
             and t.status in ('open', 'in_progress', 'escalated')))
     order by (t.status = 'escalated') desc, (t.status <> 'waiting_on_customer') desc, t.updated_at desc
     limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0);
end;
$$;

create function public.case_detail(p_ticket uuid)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  result jsonb;
  st text;
begin
  select subject_type into st from public.support_tickets where id = p_ticket;
  perform public.case_check(coalesce(st, 'none'));
  select jsonb_build_object(
      'ticket', jsonb_build_object('id', t.id, 'ref', t.ref, 'subject', t.subject, 'kind', t.kind, 'status', t.status,
        'subject_type', t.subject_type, 'subject_id', t.subject_id, 'subject_label', t.subject_label,
        'from_staff', t.opened_by_staff is not null, 'started_by', sp.display_name, 'assigned_to', t.assigned_to,
        'assigned_name', ap.display_name, 'reply_by', t.reply_by, 'related_ticket', t.related_ticket,
        'resolution_code', t.resolution_code, 'resolution_note', t.resolution_note, 'created_at', t.created_at,
        'awaiting_staff_since', t.awaiting_staff_since),
      'person', jsonb_build_object('id', rp.id, 'name', rp.display_name, 'account_state', rp.account_state),
      'messages', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'role', m.author_role, 'author', mp.display_name,
                              'body', m.body, 'internal', m.internal, 'at', m.created_at) order by m.created_at)
                             from public.support_messages m join public.profiles mp on mp.id = m.author_id where m.ticket_id = t.id), '[]'),
      'attachments', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'path', a.storage_path, 'at', a.created_at) order by a.created_at)
                                 from public.support_attachments a where a.ticket_id = t.id), '[]'),
      'events', coalesce((select jsonb_agg(jsonb_build_object('event', e.event, 'actor', ep.display_name, 'at', e.created_at) order by e.id)
                           from public.support_events e left join public.profiles ep on ep.id = e.actor_id where e.ticket_id = t.id), '[]'))
    into result
    from public.support_tickets t
    join public.profiles rp on rp.id = t.requester_id
    left join public.profiles sp on sp.id = t.opened_by_staff
    left join public.profiles ap on ap.id = t.assigned_to
   where t.id = p_ticket and t.requester_id <> uid;
  if result is null then
    raise exception 'Case not found.' using errcode = 'no_data_found';
  end if;
  return result;
end;
$$;

-- Everything staff have said to people about one listing, seller, business, order or report (who, what kind, how it ended).
create function public.cases_about(p_subject_type text, p_subject_id uuid)
returns table (id uuid, ref text, kind text, status text, from_staff boolean, started_by_name text, assigned_name text, created_at timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform public.case_check(coalesce(p_subject_type, 'none'));
  return query
    select t.id, t.ref, t.kind, t.status, (t.opened_by_staff is not null), sp.display_name, ap.display_name, t.created_at
      from public.support_tickets t
      left join public.profiles sp on sp.id = t.opened_by_staff
      left join public.profiles ap on ap.id = t.assigned_to
     where t.subject_type = p_subject_type and t.subject_id = p_subject_id
     order by t.created_at desc limit 50;
end;
$$;

create function public.case_claim(p_ticket uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t public.support_tickets;
begin
  t := public.case_work(p_ticket, false);
  if t.status in ('resolved', 'closed') then
    raise exception 'This case is already finished.' using errcode = 'check_violation';
  end if;
  if t.assigned_to is not null then
    raise exception 'Someone has already taken this case.' using errcode = 'check_violation';
  end if;
  update public.support_tickets
     set assigned_to = uid, status = case when status = 'open' then 'in_progress' else status end, updated_at = now()
   where id = t.id;
  perform public.support_log(t.id, 'claimed');
  perform public.write_audit('case.claimed', 'support_ticket', t.id::text, '{}');
end;
$$;

create function public.case_reply(p_ticket uuid, p_body text, p_internal boolean default false)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t public.support_tickets;
  msg uuid;
  days integer := public.setting_numeric('cases.reply_days', 7)::integer;
begin
  t := public.case_work(p_ticket, true);
  if t.status in ('resolved', 'closed') then
    raise exception 'This case is finished. Reopening is up to the user.' using errcode = 'check_violation';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) < 1 or char_length(p_body) > 2000 then
    raise exception 'Write a message first (up to 2000 characters).' using errcode = 'check_violation';
  end if;
  insert into public.support_messages (ticket_id, author_id, author_role, body, internal)
  values (t.id, uid, 'staff', btrim(p_body), coalesce(p_internal, false))
  returning id into msg;
  if not coalesce(p_internal, false) then
    update public.support_tickets
       set first_response_at = coalesce(first_response_at, now()),
           first_response_by = case when first_response_at is null then uid else first_response_by end,
           status = case when status in ('open', 'in_progress') then 'waiting_on_customer' else status end,
           reply_by = case when opened_by_staff is not null then clock_timestamp() + make_interval(days => days) else reply_by end,
           due_at = case when opened_by_staff is not null then clock_timestamp() + make_interval(days => days) else due_at end,
           updated_at = now()
     where id = t.id;
    perform public.write_audit('case.message', 'support_ticket', t.id::text, jsonb_build_object('message', msg));
  else
    update public.support_tickets set updated_at = now() where id = t.id;
    perform public.support_log(t.id, 'internal_note');
  end if;
end;
$$;

create function public.case_close(p_ticket uuid, p_code text, p_note text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t public.support_tickets;
begin
  if p_code not in ('fixed', 'explained', 'no_action', 'duplicate', 'not_resolvable') then
    raise exception 'Choose how it ended.' using errcode = 'check_violation';
  end if;
  t := public.case_work(p_ticket, true);
  if t.status in ('resolved', 'closed') then
    raise exception 'This case is already finished.' using errcode = 'check_violation';
  end if;
  if p_note is null or char_length(btrim(p_note)) < 10 then
    raise exception 'Write what was done (at least 10 characters).' using errcode = 'check_violation';
  end if;
  update public.support_tickets
     set status = 'resolved', resolution_code = p_code, resolution_note = left(btrim(p_note), 1000),
         resolved_at = now(), resolved_by = uid, updated_at = now()
   where id = t.id;
  perform public.support_log(t.id, 'resolved', jsonb_build_object('code', p_code));
  perform public.write_audit('case.closed', 'support_ticket', t.id::text, jsonb_build_object('code', p_code));
end;
$$;

-- Counts for the staff screen header.
create function public.case_overview()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support') or public.has_staff_role('moderator')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'open', (select count(*) from public.support_tickets t where t.subject_type is not null and t.requester_id <> uid and public.case_scope(t.subject_type) and t.status not in ('resolved', 'closed')),
    'waiting_on_user', (select count(*) from public.support_tickets t where t.subject_type is not null and t.requester_id <> uid and public.case_scope(t.subject_type) and t.status = 'waiting_on_customer'),
    'unassigned', (select count(*) from public.support_tickets t where t.subject_type is not null and t.requester_id <> uid and public.case_scope(t.subject_type) and t.assigned_to is null and t.status not in ('resolved', 'closed')),
    'late_followups', (select count(*) from public.support_tickets t
                        where t.subject_type is not null and t.requester_id <> uid and public.case_scope(t.subject_type)
                          and t.awaiting_staff_since is not null and t.status in ('open', 'in_progress', 'escalated')
                          and t.awaiting_staff_since < now() - make_interval(hours => public.setting_numeric('support.sla_hours.' || t.priority, 24)::integer))
  );
end;
$$;

-- Run daily: a case nobody answered by its reply-by date closes, and the user is told.
create function public.close_unanswered_cases()
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  r record;
  n integer := 0;
begin
  for r in select id, requester_id, ref from public.support_tickets
            where opened_by_staff is not null and status = 'waiting_on_customer' and reply_by < now()
            for update skip locked loop
    update public.support_tickets
       set status = 'closed', closed_at = now(), updated_at = now(), resolution_code = 'no_reply',
           resolution_note = 'No reply by the date given. You can write to us again any time.'
     where id = r.id;
    insert into public.support_events (ticket_id, actor_id, event) values (r.id, null, 'auto_closed_no_reply');
    perform public.notify(r.requester_id, 'account', 'support.case_closed', 'A message from YOUcart was closed',
      'We did not hear back, so we closed it. You can write to us again any time.', '/support/' || r.id, 'casenoreply:' || r.id);
    n := n + 1;
  end loop;
  return n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Users: complain about something specific, and see messages from YOUcart
-- ---------------------------------------------------------------------------

create function public.open_ticket_about(
  p_category text, p_subject text, p_description text, p_subject_type text, p_subject_id uuid
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  cat public.support_categories;
  label text;
  prio text;
  new_id uuid;
  l public.listings;
  b public.businesses;
  o public.orders;
begin
  if uid is null then
    raise exception 'Sign in to contact support.' using errcode = 'insufficient_privilege';
  end if;
  if p_subject_type is null or p_subject_type not in ('listing', 'seller', 'business', 'order') or p_subject_id is null then
    raise exception 'Say what this is about: a listing, a seller, a business or an order.' using errcode = 'check_violation';
  end if;
  select * into cat from public.support_categories where key = p_category and active;
  if not found then
    raise exception 'Choose what the problem is about.' using errcode = 'check_violation';
  end if;
  if char_length(btrim(coalesce(p_subject, ''))) < 5 or char_length(btrim(coalesce(p_description, ''))) < 10 then
    raise exception 'Say a little more: a short title and at least a sentence of detail.' using errcode = 'check_violation';
  end if;

  if p_subject_type = 'listing' then
    select * into l from public.listings where id = p_subject_id;
    if not found then raise exception 'That listing was not found.' using errcode = 'no_data_found'; end if;
    if l.seller_id = uid then raise exception 'That is your own listing.' using errcode = 'check_violation'; end if;
    label := 'listing "' || left(l.title, 70) || '"';
  elsif p_subject_type = 'seller' then
    if p_subject_id = uid then raise exception 'That is you.' using errcode = 'check_violation'; end if;
    select 'seller ' || left(display_name, 70) into label from public.profiles where id = p_subject_id;
    if label is null then raise exception 'That person was not found.' using errcode = 'no_data_found'; end if;
  elsif p_subject_type = 'business' then
    select * into b from public.businesses where id = p_subject_id;
    if not found then raise exception 'That business was not found.' using errcode = 'no_data_found'; end if;
    if b.owner_id = uid or exists (select 1 from public.business_members m where m.business_id = b.id and m.user_id = uid) then
      raise exception 'That is your own business.' using errcode = 'check_violation';
    end if;
    label := 'business "' || left(b.name, 70) || '"';
  else
    select * into o from public.orders where id = p_subject_id;
    if not found or uid not in (o.buyer_id, o.seller_id) then
      raise exception 'That order is not yours.' using errcode = 'insufficient_privilege';
    end if;
    label := 'order ' || o.ref;
  end if;

  if (select count(*) from public.support_tickets where requester_id = uid and status not in ('resolved', 'closed'))
       >= public.setting_numeric('support.max_open_per_user', 5) then
    raise exception 'You already have several open tickets. Please wait for a reply, or close one you no longer need.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('ticket', 5, 1440);

  prio := cat.default_priority;
  insert into public.support_tickets (requester_id, category, subject, description, order_id, priority, due_at, subject_type, subject_id, subject_label)
  values (uid, p_category, btrim(p_subject), btrim(p_description), case when p_subject_type = 'order' then p_subject_id end, prio,
          clock_timestamp() + make_interval(hours => public.setting_numeric('support.sla_hours.' || prio, 24)::integer),
          p_subject_type, p_subject_id, left(label, 120))
  returning id into new_id;
  insert into public.support_messages (ticket_id, author_id, author_role, body) values (new_id, uid, 'customer', btrim(p_description));
  perform public.support_log(new_id, 'opened', jsonb_build_object('category', p_category, 'priority', prio, 'subject_type', p_subject_type));
  return new_id;
end;
$$;

-- The list now says which tickets were started by our team and when to reply by.
drop function public.my_tickets(integer);
create function public.my_tickets(p_limit integer default 50)
returns table (id uuid, ref text, subject text, category text, status text, order_id uuid, created_at timestamptz,
               updated_at timestamptz, unread_reply boolean, from_staff boolean, kind text, subject_label text, reply_by timestamptz)
language sql stable security definer set search_path = ''
as $$
  select t.id, t.ref, t.subject, t.category, t.status, t.order_id, t.created_at, t.updated_at,
         exists (select 1 from public.support_messages m
                  where m.ticket_id = t.id and m.author_role = 'staff' and not m.internal
                    and m.created_at = (select max(m2.created_at) from public.support_messages m2 where m2.ticket_id = t.id and not m2.internal)),
         (t.opened_by_staff is not null), t.kind, t.subject_label,
         case when t.status = 'waiting_on_customer' then t.reply_by end
    from public.support_tickets t
   where t.requester_id = (select auth.uid())
   order by t.updated_at desc limit least(greatest(p_limit, 1), 100);
$$;

-- Notification wording: a case started by staff says so, and never names the staff member.
create or replace function public.notify_support_message()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  t public.support_tickets;
begin
  if new.author_role = 'staff' and not new.internal then
    select * into t from public.support_tickets where id = new.ticket_id;
    -- The message text stays out of the notification. The person reads it in the app.
    if t.opened_by_staff is not null and not exists (select 1 from public.support_messages m where m.ticket_id = t.id and m.id <> new.id and not m.internal) then
      perform public.notify(t.requester_id, 'account', 'support.case', 'A message from YOUcart',
        'About ' || coalesce(t.subject_label, 'your account') || '. Open it to read and reply.', '/support/' || t.id, 'supmsg:' || new.id);
    else
      perform public.notify(t.requester_id, 'account', 'support.reply', 'YOUcart replied to ' || t.ref,
        'Open the conversation to read the reply.', '/support/' || t.id, 'supmsg:' || new.id);
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.notify_support_resolved()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.opened_by_staff is not null then
    perform public.notify(new.requester_id, 'account', 'support.case_resolved', 'A message from YOUcart was closed',
      'Open it to see how it ended.', '/support/' || new.id, 'supres:' || new.id || ':' || new.reopened_count);
  else
    perform public.notify(new.requester_id, 'account', 'support.resolved', 'Your ticket ' || new.ref || ' was resolved',
      'Open it to see what was done, and tell us how we did.', '/support/' || new.id,
      'supres:' || new.id || ':' || new.reopened_count);
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- The daily jobs now close finished and unanswered tickets too (close_resolved_tickets was never scheduled before)
-- ---------------------------------------------------------------------------

create or replace function public.run_retention_jobs()
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  result jsonb := '{}'::jsonb;
  n integer;
begin
  perform public.purge_expired_data();
  result := result || jsonb_build_object('purge_expired_data', 'done');
  select public.purge_old_listing_views() into n;
  result := result || jsonb_build_object('listing_views_deleted', n);
  select public.purge_old_notifications() into n;
  result := result || jsonb_build_object('notifications_deleted', n);
  select public.purge_old_client_errors() into n;
  result := result || jsonb_build_object('crash_reports_deleted', n);
  perform public.purge_old_birthday_access_logs();
  result := result || jsonb_build_object('birthday_logs', 'done');
  select public.retention_scrub_applications() into n;
  result := result || jsonb_build_object('application_numbers_cleared', n);
  select count(*) into n from public.verification_documents where deleted_at is null and purge_after is not null and purge_after <= now();
  result := result || jsonb_build_object('documents_waiting_for_file_deletion', n);
  select public.close_resolved_tickets() into n;
  result := result || jsonb_build_object('resolved_tickets_closed', n);
  select public.close_unanswered_cases() into n;
  result := result || jsonb_build_object('unanswered_cases_closed', n);
  perform public.write_audit('retention.run', 'system', 'retention', result);
  return result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Permissions
-- ---------------------------------------------------------------------------

revoke execute on function
  public.staff_text_problem(text), public.staff_message_guard(), public.support_message_clock(),
  public.case_scope(text), public.case_check(text), public.case_work(uuid, boolean),
  public.case_templates_list(),
  public.case_start(text, text, uuid, text, uuid, uuid, integer),
  public.case_queue(text, integer, integer), public.case_detail(uuid), public.cases_about(text, uuid),
  public.case_claim(uuid), public.case_reply(uuid, text, boolean), public.case_close(uuid, text, text), public.case_overview(),
  public.close_unanswered_cases(), public.open_ticket_about(text, text, text, text, uuid), public.my_tickets(integer),
  public.run_retention_jobs()
from public, anon, authenticated;

grant execute on function
  public.case_templates_list(),
  public.case_start(text, text, uuid, text, uuid, uuid, integer),
  public.case_queue(text, integer, integer), public.case_detail(uuid), public.cases_about(text, uuid),
  public.case_claim(uuid), public.case_reply(uuid, text, boolean), public.case_close(uuid, text, text), public.case_overview(),
  public.open_ticket_about(text, text, text, text, uuid), public.my_tickets(integer)
to authenticated;
grant execute on function public.close_unanswered_cases(), public.run_retention_jobs() to service_role;
