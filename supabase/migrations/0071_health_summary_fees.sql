-- The staff health summary also shows unpaid seller fees, so staff see overdue money at a glance.
create or replace function public.staff_health_summary() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  top jsonb;
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select coalesce(jsonb_agg(t order by t.total desc), '[]') into top from (
    select message, route, platform, sum(occurrences)::integer as total, max(last_seen) as last_seen
      from public.client_errors where last_seen > now() - interval '24 hours'
     group by message, route, platform order by sum(occurrences) desc limit 5
  ) t;
  return jsonb_build_object(
    'errors_24h', (select coalesce(sum(occurrences), 0) from public.client_errors where last_seen > now() - interval '24 hours'),
    'error_kinds_24h', (select count(distinct fingerprint) from public.client_errors where last_seen > now() - interval '24 hours'),
    'top_errors', top,
    'tickets_late', (select count(*) from public.support_tickets where status in ('open', 'in_progress', 'waiting_on_customer', 'escalated') and due_at < now()),
    'tickets_unassigned', (select count(*) from public.support_tickets where status in ('open', 'escalated') and assigned_to is null),
    'seller_applications_waiting', (select count(*) from public.seller_applications where status in ('submitted', 'under_review')),
    'listings_waiting', (select count(*) from public.listings where moderation_status = 'pending' and status <> 'removed'),
    'reports_open', (select count(*) from public.reports where status in ('open', 'in_review')),
    'disputes_open', (select count(*) from public.disputes where status in ('open', 'awaiting_info')),
    'notifications_failed_24h', (select count(*) from public.notification_deliveries where status in ('failed', 'dead') and created_at > now() - interval '24 hours'),
    'fees_owed_zmw', (select coalesce(sum(amount_zmw), 0) from public.ledger_entries where status = 'accrued'),
    'sellers_owing', (select count(distinct user_id) from public.ledger_entries where status = 'accrued'),
    'sellers_blocked', (select count(*) from (select distinct user_id from public.ledger_entries where status = 'accrued') u where (select blocked from public.fee_debt_state(u.user_id))),
    'checked_at', now()
  );
end;
$$;
