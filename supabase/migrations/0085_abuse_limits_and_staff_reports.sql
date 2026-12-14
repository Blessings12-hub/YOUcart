-- 0085: abuse limits on the actions people can write directly, plus staff reports:
--   security_signals()        accounts with unusual sign-in activity (tech admin only)
--   daily_operations_summary  one day at a glance (any staff; money only for finance and tech admin)
--   staff_activity_report     what each staff member did (tech admin only)
--   seller_performance        sellers ranked by problems (trust staff)

-- 1. Rate limits. enforce_rate_limit() reads the numbers from platform settings (rate_limit.<action>.max/window_minutes).
create function public.rl_appeal() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('appeal', 10, 1440); return new; end $$;
create function public.rl_review() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('review', 30, 1440); return new; end $$;
create function public.rl_block() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('block', 60, 60); return new; end $$;
create function public.rl_favourite() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('favourite', 200, 60); return new; end $$;
create function public.rl_saved_search() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('saved_search', 30, 1440); return new; end $$;
create function public.rl_dispute_evidence() returns trigger language plpgsql security definer set search_path = '' as $$
begin perform public.enforce_rate_limit('dispute_evidence', 40, 1440); return new; end $$;

create trigger appeals_rate before insert on public.appeals for each row execute function public.rl_appeal();
create trigger reviews_rate before insert on public.reviews for each row execute function public.rl_review();
create trigger blocks_rate before insert on public.blocks for each row execute function public.rl_block();
create trigger favourites_rate before insert on public.favourites for each row execute function public.rl_favourite();
create trigger saved_searches_rate before insert on public.saved_searches for each row execute function public.rl_saved_search();
create trigger dispute_evidence_rate before insert on public.dispute_evidence for each row execute function public.rl_dispute_evidence();

revoke execute on function public.rl_appeal(), public.rl_review(), public.rl_block(), public.rl_favourite(),
  public.rl_saved_search(), public.rl_dispute_evidence() from public, anon, authenticated;

-- 2. Unusual sign-in activity, from the sign-in sessions the login system keeps.
create function public.security_signals(p_days integer default 1)
returns table (user_id uuid, display_name text, sessions integer, distinct_ips integer, last_sign_in timestamptz, signal text)
language plpgsql stable security definer set search_path = '' as $$
declare since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 1), 1), 30));
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return query
    select s.user_id, p.display_name, count(*)::integer, count(distinct s.ip)::integer, max(s.created_at),
           case when count(distinct s.ip) >= 4 then 'Signed in from 4 or more different addresses'
                when count(*) >= 8 then 'Many new sign-ins in a short time'
                when exists (select 1 from public.admin_roles r where r.user_id = s.user_id) and count(distinct s.ip) >= 3
                  then 'Staff account used from 3 or more addresses' end
      from auth.sessions s
      left join public.profiles p on p.id = s.user_id
     where s.created_at >= since
     group by s.user_id, p.display_name
    having count(distinct s.ip) >= 4 or count(*) >= 8
        or (exists (select 1 from public.admin_roles r where r.user_id = s.user_id) and count(distinct s.ip) >= 3)
     order by 4 desc, 3 desc
     limit 100;
end $$;

-- 3. One day at a glance.
create function public.daily_operations_summary(p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  d date := coalesce(p_date, (now() at time zone 'Africa/Lusaka')::date);
  a timestamptz := (d::timestamp at time zone 'Africa/Lusaka');
  b timestamptz := ((d + 1)::timestamp at time zone 'Africa/Lusaka');
  money boolean := public.has_staff_role('tech_admin') or public.has_staff_role('finance');
  out jsonb;
begin
  if not (public.is_staff() or money) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  out := jsonb_build_object(
    'date', d,
    'new_accounts', (select count(*) from public.profiles where created_at >= a and created_at < b),
    'new_listings', (select count(*) from public.listings where created_at >= a and created_at < b),
    'listings_waiting_review', (select count(*) from public.listings where status = 'active' and moderation_status = 'pending'),
    'orders_placed', (select count(*) from public.orders where created_at >= a and created_at < b),
    'orders_completed', (select count(*) from public.orders where completed_at >= a and completed_at < b),
    'orders_cancelled', (select count(*) from public.orders where status::text in ('cancelled', 'declined') and updated_at >= a and updated_at < b),
    'reports_opened', (select count(*) from public.reports where created_at >= a and created_at < b),
    'reports_waiting', (select count(*) from public.reports where status::text in ('open', 'in_review')),
    'disputes_opened', (select count(*) from public.disputes where created_at >= a and created_at < b),
    'disputes_open', (select count(*) from public.disputes where resolved_at is null),
    'appeals_waiting', (select count(*) from public.appeals where reviewed_at is null),
    'tickets_opened', (select count(*) from public.support_tickets where created_at >= a and created_at < b),
    'tickets_waiting_for_staff', (select count(*) from public.support_tickets where awaiting_staff_since is not null and resolved_at is null),
    'tickets_resolved', (select count(*) from public.support_tickets where resolved_at >= a and resolved_at < b),
    'risk_flags_new', (select count(*) from public.risk_flags where created_at >= a and created_at < b));
  if money then
    out := out || jsonb_build_object(
      'payments_succeeded_zmw', (select coalesce(sum(amount_zmw), 0) from public.payments where status = 'succeeded' and created_at >= a and created_at < b),
      'payments_needing_review', (select count(*) from public.payments where needs_review),
      'commission_charged_zmw', (select coalesce(sum(amount_zmw), 0) from public.ledger_entries where kind = 'commission' and created_at >= a and created_at < b),
      'fees_unpaid_zmw', (select coalesce(sum(amount_zmw), 0) from public.ledger_entries where status = 'accrued'));
  end if;
  return out;
end $$;

-- 4. What each staff member did (decisions, replies, settings changes).
create function public.staff_activity_report(p_days integer default 7)
returns table (staff_id uuid, display_name text, listing_decisions integer, ticket_replies integer, audit_actions integer, last_active timestamptz)
language plpgsql stable security definer set search_path = '' as $$
declare since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 7), 1), 90));
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return query
    with people as (select distinct r.user_id as id from public.admin_roles r),
    dec as (select reviewer_id as id, count(*)::integer n, max(created_at) at from public.listing_reviews where reviewer_id is not null and created_at >= since group by 1),
    rep as (select author_id as id, count(*)::integer n, max(created_at) at from public.support_messages where author_role <> 'customer' and created_at >= since group by 1),
    aud as (select actor_id as id, count(*)::integer n, max(created_at) at from public.audit_logs where actor_id is not null and created_at >= since group by 1)
    select p.id, pr.display_name, coalesce(dec.n, 0), coalesce(rep.n, 0), coalesce(aud.n, 0),
           greatest(dec.at, rep.at, aud.at)
      from people p
      left join public.profiles pr on pr.id = p.id
      left join dec on dec.id = p.id left join rep on rep.id = p.id left join aud on aud.id = p.id
     order by 6 desc nulls last;
end $$;

-- 5. Sellers ranked by problems, for trust staff.
create function public.seller_performance(p_days integer default 90, p_limit integer default 50)
returns table (seller_id uuid, seller_name text, orders integer, completed integer, cancelled integer, cancel_rate numeric,
               disputes integer, average_rating numeric, review_count integer)
language plpgsql stable security definer set search_path = '' as $$
declare since timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 90), 7), 365));
begin
  perform public.analytics_staff_check('trust');
  return query
    with o as (
      select x.seller_id, count(*)::integer orders,
             count(*) filter (where x.status::text = 'completed')::integer completed,
             count(*) filter (where x.status::text in ('cancelled', 'declined') and coalesce(x.cancelled_by, '') <> 'buyer')::integer cancelled
        from public.orders x where x.created_at >= since group by 1),
    d as (
      select x.seller_id, count(*)::integer n from public.disputes dp join public.orders x on x.id = dp.order_id
       where dp.created_at >= since group by 1)
    select o.seller_id, pr.display_name, o.orders, o.completed, o.cancelled,
           round(100.0 * o.cancelled / nullif(o.orders, 0), 1), coalesce(d.n, 0),
           nullif(st.average_rating, 0), coalesce(st.review_count, 0)
      from o
      left join d on d.seller_id = o.seller_id
      left join public.profiles pr on pr.id = o.seller_id
      left join public.seller_stats st on st.seller_id = o.seller_id
     order by coalesce(d.n, 0) desc, round(100.0 * o.cancelled / nullif(o.orders, 0), 1) desc nulls last
     limit least(greatest(coalesce(p_limit, 50), 1), 200);
end $$;

grant execute on function public.security_signals(integer), public.daily_operations_summary(date),
  public.staff_activity_report(integer), public.seller_performance(integer, integer) to authenticated;
revoke execute on function public.security_signals(integer), public.daily_operations_summary(date),
  public.staff_activity_report(integer), public.seller_performance(integer, integer) from public, anon;
