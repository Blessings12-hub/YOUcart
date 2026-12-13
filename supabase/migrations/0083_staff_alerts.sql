-- Staff alerts. Until now only customers were told things. Now the right staff are told, and each alert opens the exact
-- ticket, report, dispute or application it is about:
--   * a new support ticket            -> the person it is assigned to, otherwise everyone with support access
--   * a customer reply on a ticket    -> the person who took it, otherwise everyone with support access
--   * a new report, dispute or appeal -> everyone with moderation access
--   * a seller or business application sent in for review -> everyone with moderation access
--   * a listing waiting for review    -> everyone with moderation access
-- A problem while alerting must never stop the report, ticket or application itself from being saved, so every
-- trigger swallows its own errors.

create or replace function public.notify_staff_with(
  p_permission text, p_type text, p_title text, p_body text, p_link text, p_dedupe text, p_except uuid default null
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  person uuid;
begin
  for person in select public.staff_people_with(p_permission) loop
    if person is distinct from p_except then
      perform public.notify(person, 'staff', p_type, p_title, p_body, p_link, p_dedupe || ':' || person);
    end if;
  end loop;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
end;
$$;
revoke all on function public.notify_staff_with(text, text, text, text, text, text, uuid) from public, anon, authenticated;

-- Tickets
create or replace function public.notify_staff_new_ticket()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.opened_by_staff is not null then
    return new;
  end if;
  if new.assigned_to is not null then
    perform public.notify(new.assigned_to, 'staff', 'staff.ticket_new', 'New support ticket ' || new.ref, left(new.subject, 120),
      '/helpdesk/ticket/' || new.id, 'staff.ticket_new:' || new.id || ':' || new.assigned_to);
  else
    perform public.notify_staff_with('support.access', 'staff.ticket_new', 'New support ticket ' || new.ref, left(new.subject, 120),
      '/helpdesk/ticket/' || new.id, 'staff.ticket_new:' || new.id, new.requester_id);
  end if;
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists support_tickets_staff_alert on public.support_tickets;
create trigger support_tickets_staff_alert after insert on public.support_tickets
  for each row execute function public.notify_staff_new_ticket();

create or replace function public.notify_staff_customer_reply()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  t public.support_tickets;
begin
  if new.author_role <> 'customer' or new.internal then
    return new;
  end if;
  -- The first message is the ticket itself, already announced by the new-ticket alert.
  if (select count(*) from public.support_messages m where m.ticket_id = new.ticket_id) <= 1 then
    return new;
  end if;
  select * into t from public.support_tickets where id = new.ticket_id;
  if not found then
    return new;
  end if;
  if t.assigned_to is not null then
    perform public.notify(t.assigned_to, 'staff', 'staff.ticket_reply', 'Customer replied on ' || t.ref, left(new.body, 120),
      '/helpdesk/ticket/' || t.id, 'staff.ticket_reply:' || new.id || ':' || t.assigned_to);
  else
    perform public.notify_staff_with('support.access', 'staff.ticket_reply', 'Customer replied on ' || t.ref, left(new.body, 120),
      '/helpdesk/ticket/' || t.id, 'staff.ticket_reply:' || new.id, t.requester_id);
  end if;
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists support_messages_staff_alert on public.support_messages;
create trigger support_messages_staff_alert after insert on public.support_messages
  for each row execute function public.notify_staff_customer_reply();

-- Reports, disputes and appeals
create or replace function public.notify_staff_new_report()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.notify_staff_with('moderation.access', 'staff.report_new', 'New report', 'A ' || new.target_type::text || ' was reported: ' || replace(new.reason::text, '_', ' '),
    '/admin/report/' || new.id, 'staff.report_new:' || new.id, new.reporter_id);
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists reports_staff_alert on public.reports;
create trigger reports_staff_alert after insert on public.reports
  for each row execute function public.notify_staff_new_report();

create or replace function public.notify_staff_new_dispute()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.notify_staff_with('moderation.access', 'staff.dispute_new', 'New dispute', 'A buyer or seller opened a dispute on an order.',
    '/admin/dispute/' || new.id, 'staff.dispute_new:' || new.id, new.opened_by);
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists disputes_staff_alert on public.disputes;
create trigger disputes_staff_alert after insert on public.disputes
  for each row execute function public.notify_staff_new_dispute();

create or replace function public.notify_staff_new_appeal()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.notify_staff_with('moderation.access', 'staff.appeal_new', 'New appeal', left(new.message, 120),
    '/admin/appeals', 'staff.appeal_new:' || new.id, new.user_id);
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists appeals_staff_alert on public.appeals;
create trigger appeals_staff_alert after insert on public.appeals
  for each row execute function public.notify_staff_new_appeal();

-- Applications sent in for review
create or replace function public.notify_staff_application()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  kind text := case tg_table_name when 'seller_applications' then 'seller' else 'business' end;
begin
  if new.status = 'submitted' and (tg_op = 'INSERT' or old.status is distinct from 'submitted') and new.assigned_to is null then
    perform public.notify_staff_with('moderation.access', 'staff.application_new', 'New ' || kind || ' application', 'Waiting for review.',
      '/trust/' || kind || '-application/' || new.id, 'staff.application:' || new.id || ':' || coalesce(new.submitted_at::text, 'x'), new.user_id);
  end if;
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists seller_applications_staff_alert on public.seller_applications;
create trigger seller_applications_staff_alert after insert or update of status on public.seller_applications
  for each row execute function public.notify_staff_application();
drop trigger if exists business_applications_staff_alert on public.business_applications;
create trigger business_applications_staff_alert after insert or update of status on public.business_applications
  for each row execute function public.notify_staff_application();

-- Listings waiting for review
create or replace function public.notify_staff_listing_waiting()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'active' and new.moderation_status = 'pending'
     and (tg_op = 'INSERT' or old.moderation_status is distinct from 'pending' or old.status is distinct from 'active') then
    perform public.notify_staff_with('moderation.access', 'staff.listing_waiting', 'A listing is waiting for review', left(new.title, 120),
      '/admin/listings', 'staff.listing:' || new.id || ':' || (extract(epoch from clock_timestamp()) * 1000000)::bigint, new.seller_id);
  end if;
  return new;
exception when others then
  raise warning 'staff alert failed: %', sqlerrm;
  return new;
end;
$$;
drop trigger if exists listings_staff_alert on public.listings;
create trigger listings_staff_alert after insert or update of status, moderation_status on public.listings
  for each row execute function public.notify_staff_listing_waiting();
