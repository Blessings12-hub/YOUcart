-- 0104: delivery department, milestone 6: failed deliveries, incidents and disputes, the permanent money record (ledger) and settlements.
-- OFF with the department switch; settlements also need delivery.settlement.enabled (stays OFF until a lawyer and a payment provider have approved).
-- This records who is owed what. It never moves real money. Rollback plan: leave the switches off.

insert into public.platform_settings (key, value, note) values
  ('delivery.attempts.max', '2', 'Delivery attempts at the buyer before a job is marked failed.'),
  ('delivery.dispute_window_hours', '48', 'Hours after delivery during which a buyer or seller can report a problem. Pay is not settled before this ends.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Incidents and disputes
-- ---------------------------------------------------------------------------

create table public.delivery_incidents (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.delivery_jobs (id) on delete cascade,
  order_id uuid not null references public.orders (id) on delete restrict,
  kind text not null check (kind in ('buyer_unavailable', 'seller_unavailable', 'wrong_address', 'item_damaged', 'refused', 'not_received', 'other')),
  source text not null check (source in ('driver', 'buyer', 'seller', 'system')),
  status text not null default 'open' check (status in ('open', 'resolved')),
  is_dispute boolean not null default false,
  opened_by uuid references public.profiles (id) on delete set null,
  note text check (note is null or char_length(note) <= 500),
  outcome text check (outcome in ('upheld', 'rejected', 'no_fault')),
  reversal text check (reversal in ('none', 'company', 'all')),
  resolution_note text check (resolution_note is null or char_length(resolution_note) <= 500),
  resolved_by uuid references public.profiles (id) on delete set null,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  check ((status = 'open') = (resolved_at is null))
);
create index delivery_incidents_job_idx on public.delivery_incidents (job_id, status);
create index delivery_incidents_order_idx on public.delivery_incidents (order_id);
create index delivery_incidents_opener_idx on public.delivery_incidents (opened_by);
create index delivery_incidents_resolver_idx on public.delivery_incidents (resolved_by);
alter table public.delivery_incidents enable row level security;

-- ---------------------------------------------------------------------------
-- The permanent record of who earned what. Rows are never changed or removed: a refund is a new, negative row that points at the old one.
-- ---------------------------------------------------------------------------

create table public.allocation_ledger (
  id bigint generated always as identity primary key,
  order_id uuid not null references public.orders (id) on delete restrict,
  job_id uuid not null references public.delivery_jobs (id) on delete restrict,
  kind text not null check (kind in ('seller_share', 'commission', 'delivery_company', 'youcart_subsidy', 'provider_fee', 'reversal')),
  party text not null check (party in ('seller', 'youcart', 'company')),
  company_id uuid references public.delivery_companies (id) on delete restrict,
  seller_id uuid references public.profiles (id) on delete restrict,
  amount_zmw numeric(12, 2) not null,
  reverses_id bigint unique references public.allocation_ledger (id) on delete restrict,
  incident_id uuid references public.delivery_incidents (id) on delete restrict,
  snapshot jsonb,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  check ((kind = 'reversal') = (reverses_id is not null)),
  check ((kind = 'reversal' and amount_zmw < 0) or (kind <> 'reversal' and amount_zmw > 0))
);
-- one earning row per kind per job: nothing can be posted twice
create unique index allocation_ledger_once on public.allocation_ledger (job_id, kind) where kind <> 'reversal';
create index allocation_ledger_order_idx on public.allocation_ledger (order_id);
create index allocation_ledger_company_idx on public.allocation_ledger (company_id, kind);
create index allocation_ledger_seller_idx on public.allocation_ledger (seller_id);
create index allocation_ledger_incident_idx on public.allocation_ledger (incident_id);
create index allocation_ledger_creator_idx on public.allocation_ledger (created_by);
alter table public.allocation_ledger enable row level security;
create trigger allocation_ledger_frozen before update or delete on public.allocation_ledger
  for each row execute function public.immutable_row();

create table public.delivery_settlements (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.delivery_companies (id) on delete restrict,
  total_zmw numeric(12, 2) not null check (total_zmw > 0),
  status text not null default 'pending' check (status in ('pending', 'paid')),
  reference text check (reference is null or char_length(reference) <= 120),
  created_by uuid references public.profiles (id) on delete set null,
  paid_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  paid_at timestamptz,
  check ((status = 'paid') = (paid_at is not null))
);
create index delivery_settlements_company_idx on public.delivery_settlements (company_id, status);
create index delivery_settlements_creator_idx on public.delivery_settlements (created_by);
create index delivery_settlements_payer_idx on public.delivery_settlements (paid_by);
alter table public.delivery_settlements enable row level security;

-- A ledger row can be in only one settlement, ever (the duplicate-payment guard).
create table public.delivery_settlement_items (
  ledger_id bigint primary key references public.allocation_ledger (id) on delete restrict,
  settlement_id uuid not null references public.delivery_settlements (id) on delete restrict
);
create index delivery_settlement_items_idx on public.delivery_settlement_items (settlement_id);
alter table public.delivery_settlement_items enable row level security;

-- ---------------------------------------------------------------------------
-- Ledger posting: automatic, the moment a job is delivered
-- ---------------------------------------------------------------------------

create function public.delivery_ledger_post() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare a public.order_allocations;
begin
  if new.status <> 'delivered' or old.status = 'delivered' then return new; end if;
  select * into a from public.order_allocations where order_id = new.order_id;
  if not found then return new; end if;
  insert into public.allocation_ledger (order_id, job_id, kind, party, company_id, seller_id, amount_zmw, snapshot) values
    (new.order_id, new.id, 'seller_share', 'seller', null, a.seller_id, a.seller_receives_zmw, a.rules),
    (new.order_id, new.id, 'commission', 'youcart', null, null, a.commission_zmw, a.rules);
  if a.delivery_company_zmw > 0 and new.company_id is not null then
    insert into public.allocation_ledger (order_id, job_id, kind, party, company_id, amount_zmw, snapshot)
    values (new.order_id, new.id, 'delivery_company', 'company', new.company_id, a.delivery_company_zmw, a.rules);
  end if;
  if a.subsidy_funded_by = 'youcart' and a.subsidy_zmw > 0 then
    insert into public.allocation_ledger (order_id, job_id, kind, party, amount_zmw, snapshot)
    values (new.order_id, new.id, 'youcart_subsidy', 'youcart', a.subsidy_zmw, a.rules);
  end if;
  return new;
end;
$$;
create trigger delivery_jobs_ledger after update of status on public.delivery_jobs
  for each row execute function public.delivery_ledger_post();

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create function public.delivery_notify_oversight(p_job uuid, p_type text, p_title text, p_body text, p_key text) returns void
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; r record;
begin
  select * into j from public.delivery_jobs where id = p_job;
  if j.company_id is not null then
    for r in select user_id from public.delivery_company_members where company_id = j.company_id loop
      perform public.notify(r.user_id, 'account', p_type, p_title, p_body, '/delivery-company', p_key || ':' || r.user_id);
    end loop;
  end if;
  for r in select user_id from public.delivery_admins loop
    perform public.notify(r.user_id, 'account', p_type, p_title, p_body, '/delivery-admin', p_key || ':' || r.user_id);
  end loop;
end;
$$;

create function public.delivery_incident_open(p_job uuid, p_kind text, p_source text, p_dispute boolean, p_note text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; iid uuid;
begin
  select * into j from public.delivery_jobs where id = p_job;
  insert into public.delivery_incidents (job_id, order_id, kind, source, is_dispute, opened_by, note)
  values (p_job, j.order_id, p_kind, p_source, p_dispute, (select auth.uid()), left(nullif(btrim(coalesce(p_note, '')), ''), 500)) returning id into iid;
  perform public.delivery_job_log(p_job, case p_source when 'driver' then 'driver' when 'buyer' then 'buyer' when 'seller' then 'seller' else 'system' end,
    case when p_dispute then 'dispute opened: ' else 'problem: ' end || p_kind, j.status, j.status, p_note);
  perform public.delivery_notify_oversight(p_job, 'delivery_incident', case when p_dispute then 'Delivery dispute' else 'Delivery problem' end,
    'A delivery has a problem (' || replace(p_kind, '_', ' ') || ').', 'delivery_incident:' || iid);
  return iid;
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver reports a failed attempt
-- ---------------------------------------------------------------------------

create function public.delivery_job_fail(p_job uuid, p_kind text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  j public.delivery_jobs; d public.delivery_company_drivers; max_att integer := public.setting_numeric('delivery.attempts.max', 2)::integer;
  n integer; result text;
begin
  d := public.delivery_assigned_driver(p_job);
  if d.id is null then raise exception 'This delivery is not assigned to you.' using errcode = 'insufficient_privilege'; end if;
  if p_kind not in ('buyer_unavailable', 'seller_unavailable', 'wrong_address', 'item_damaged', 'refused', 'other') then
    raise exception 'Choose what went wrong.' using errcode = 'check_violation';
  end if;
  select * into j from public.delivery_jobs where id = p_job for update;
  if j.status not in ('accepted', 'collected', 'in_transit') then raise exception 'This delivery cannot be failed now.' using errcode = 'check_violation'; end if;
  if (p_kind = 'seller_unavailable') <> (j.status = 'accepted') and p_kind in ('seller_unavailable') then
    raise exception 'The seller can only be unavailable before collection.' using errcode = 'check_violation';
  end if;
  if p_kind in ('buyer_unavailable', 'wrong_address', 'refused') and j.status = 'accepted' then
    raise exception 'Collect the package first.' using errcode = 'check_violation';
  end if;
  if p_kind = 'item_damaged' and not exists (select 1 from public.delivery_proofs where job_id = j.id and kind in ('damage', 'failure')) then
    raise exception 'Take a photo of the damage first.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_fail', 30, 60);
  n := j.attempts + 1;
  perform public.delivery_incident_open(j.id, p_kind, 'driver', false, p_note);
  if j.status = 'accepted' then
    -- nothing collected: the job goes back to the company to find another driver
    update public.delivery_jobs set driver_id = null, status = 'claimed', attempts = n, updated_at = now() where id = j.id;
    update public.delivery_company_drivers set availability = 'available' where id = d.id;
    perform public.delivery_job_log(j.id, 'driver', 'pickup failed, back to the company', 'accepted', 'claimed', p_kind);
    result := 'returned_to_company';
  elsif p_kind in ('item_damaged') or n >= max_att then
    update public.delivery_jobs set status = 'failed', attempts = n, updated_at = now() where id = j.id;
    update public.delivery_company_drivers set availability = 'available' where id = d.id;
    perform public.delivery_job_log(j.id, 'driver', 'delivery failed', j.status, 'failed', p_kind);
    perform public.notify(j.buyer_id, 'orders', 'delivery_failed', 'Delivery could not be completed', 'The package will be returned. Contact the seller.', '/orders', 'delivery_failed_b:' || j.id);
    perform public.notify(j.seller_id, 'orders', 'delivery_failed', 'Delivery could not be completed', 'The package is being returned to you.', '/orders', 'delivery_failed_s:' || j.id);
    result := 'failed';
  else
    update public.delivery_jobs set attempts = n, updated_at = now() where id = j.id;
    perform public.delivery_job_log(j.id, 'driver', 'attempt failed, will try again', j.status, j.status, p_kind);
    perform public.notify(j.buyer_id, 'orders', 'delivery_missed', 'We could not reach you', 'The driver will try again. Please be available.', '/orders', 'delivery_missed:' || j.id || ':' || n);
    result := 'will_retry';
  end if;
  return jsonb_build_object('result', result, 'attempts', n);
end;
$$;

-- A failed job can be sent out again as a fresh job (manager of the company, or the delivery admin).
create function public.delivery_job_requeue(p_job uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; nid uuid; why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found or not ((j.company_id is not null and public.is_delivery_manager(j.company_id)) or public.is_delivery_admin()) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if j.status <> 'failed' then raise exception 'Only a failed delivery can be sent out again.' using errcode = 'check_violation'; end if;
  if why is null then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  if not exists (select 1 from public.orders where id = j.order_id and status = 'confirmed') then
    raise exception 'The order is no longer active.' using errcode = 'check_violation';
  end if;
  insert into public.delivery_jobs (order_id, seller_id, buyer_id, vehicle_type, pickup_location_id, drop_location_id, pickup_note, drop_address, item_title, company_allocation_zmw)
  values (j.order_id, j.seller_id, j.buyer_id, j.vehicle_type, j.pickup_location_id, j.drop_location_id, j.pickup_note, j.drop_address, j.item_title, j.company_allocation_zmw)
  returning id into nid;
  insert into public.delivery_job_events (job_id, actor_id, actor_kind, event, to_status, note)
  values (nid, (select auth.uid()), case when public.is_delivery_admin() then 'admin' else 'manager' end, 'job sent out again', 'unassigned', why);
  perform public.delivery_job_log(j.id, 'manager', 'sent out again as a new job', 'failed', 'failed', why);
  return nid;
end;
$$;

-- ---------------------------------------------------------------------------
-- Buyer or seller reports a problem; staff resolve it
-- ---------------------------------------------------------------------------

create function public.delivery_incident_report(p_job uuid, p_kind text, p_note text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; uid uuid := (select auth.uid()); who text; win integer := public.setting_numeric('delivery.dispute_window_hours', 48)::integer; delivered_at timestamptz;
begin
  select * into j from public.delivery_jobs where id = p_job;
  if not found or uid not in (j.buyer_id, j.seller_id) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  who := case when uid = j.buyer_id then 'buyer' else 'seller' end;
  if p_kind not in ('not_received', 'item_damaged', 'wrong_address', 'other') then raise exception 'Choose what went wrong.' using errcode = 'check_violation'; end if;
  if j.status not in ('collected', 'in_transit', 'delivered', 'failed') then raise exception 'There is nothing to report yet.' using errcode = 'check_violation'; end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null then raise exception 'Describe what happened.' using errcode = 'check_violation'; end if;
  if j.status = 'delivered' then
    select max(created_at) into delivered_at from public.delivery_job_events where job_id = j.id and to_status = 'delivered';
    if delivered_at + make_interval(hours => win) < now() then raise exception 'The time to report a problem has passed. Contact support.' using errcode = 'check_violation'; end if;
  end if;
  perform public.enforce_rate_limit('delivery_incident_report', 10, 60);
  return public.delivery_incident_open(p_job, p_kind, who, true, p_note);
end;
$$;

create function public.delivery_incident_resolve(p_incident uuid, p_outcome text, p_reversal text, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare i public.delivery_incidents; j public.delivery_jobs; admin boolean := public.is_delivery_admin(); r record; why text := left(nullif(btrim(coalesce(p_note, '')), ''), 500);
begin
  select * into i from public.delivery_incidents where id = p_incident for update;
  if not found then raise exception 'No such report.' using errcode = 'no_data_found'; end if;
  select * into j from public.delivery_jobs where id = i.job_id;
  if not (admin or (j.company_id is not null and public.is_delivery_manager(j.company_id))) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if i.status <> 'open' then raise exception 'Already resolved.' using errcode = 'check_violation'; end if;
  if p_outcome not in ('upheld', 'rejected', 'no_fault') or p_reversal not in ('none', 'company', 'all') then raise exception 'Unknown choice.' using errcode = 'check_violation'; end if;
  if why is null then raise exception 'Write the decision.' using errcode = 'check_violation'; end if;
  -- only YOUcart's delivery administrator can take earnings back
  if p_reversal <> 'none' and not admin then raise exception 'Only the delivery administrator can reverse earnings.' using errcode = 'insufficient_privilege'; end if;
  if p_reversal <> 'none' and p_outcome <> 'upheld' then raise exception 'Earnings can only be reversed when the report is upheld.' using errcode = 'check_violation'; end if;
  update public.delivery_incidents set status = 'resolved', outcome = p_outcome, reversal = p_reversal, resolution_note = why, resolved_by = (select auth.uid()), resolved_at = now() where id = i.id;
  if p_reversal <> 'none' then
    for r in select * from public.allocation_ledger l where l.job_id = i.job_id and l.kind <> 'reversal'
       and (p_reversal = 'all' and l.kind in ('seller_share', 'commission', 'delivery_company') or l.kind = 'delivery_company')
       and not exists (select 1 from public.allocation_ledger x where x.reverses_id = l.id)
    loop
      insert into public.allocation_ledger (order_id, job_id, kind, party, company_id, seller_id, amount_zmw, reverses_id, incident_id, created_by)
      values (r.order_id, r.job_id, 'reversal', r.party, r.company_id, r.seller_id, -r.amount_zmw, r.id, i.id, (select auth.uid()));
    end loop;
  end if;
  perform public.delivery_job_log(i.job_id, case when admin then 'admin' else 'manager' end, 'incident resolved: ' || p_outcome, j.status, j.status, why);
  perform public.delivery_audit_add(j.company_id, 'incident_resolved', 'incident', i.id::text, jsonb_build_object('outcome', p_outcome, 'reversal', p_reversal));
  perform public.notify(i.opened_by, 'orders', 'delivery_incident_resolved', 'Your delivery report was reviewed', why, '/orders', 'delivery_incident_done:' || i.id) where i.opened_by is not null;
end;
$$;

create function public.delivery_incident_list(p_company uuid default null, p_status text default 'open') returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_company is null then
    if not public.is_delivery_admin() then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  elsif not (public.is_delivery_manager(p_company) or public.is_delivery_admin()) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'job_id', i.job_id, 'kind', i.kind, 'source', i.source, 'is_dispute', i.is_dispute, 'status', i.status,
      'note', i.note, 'outcome', i.outcome, 'reversal', i.reversal, 'resolution_note', i.resolution_note, 'created_at', i.created_at) order by i.created_at desc)
    from public.delivery_incidents i join public.delivery_jobs j on j.id = i.job_id
    where (p_company is null or j.company_id = p_company) and (p_status is null or i.status = p_status)), '[]');
end;
$$;

create function public.delivery_incident_mine(p_job uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare j public.delivery_jobs; uid uuid := (select auth.uid());
begin
  select * into j from public.delivery_jobs where id = p_job;
  if not found or uid not in (j.buyer_id, j.seller_id) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'kind', i.kind, 'status', i.status, 'outcome', i.outcome, 'resolution_note', i.resolution_note, 'created_at', i.created_at)
    order by i.created_at desc) from public.delivery_incidents i where i.job_id = p_job), '[]');
end;
$$;

-- ---------------------------------------------------------------------------
-- Earnings and settlements
-- ---------------------------------------------------------------------------

-- A row is ready to pay when its job is delivered, the problem window has ended, no report is open, it was not reversed, and it is in no settlement.
create function public.delivery_eligible_rows(p_company uuid) returns setof public.allocation_ledger
language sql stable security definer set search_path = ''
as $$
  select l.* from public.allocation_ledger l
   where l.company_id = p_company and l.party = 'company'
     and not exists (select 1 from public.delivery_settlement_items s where s.ledger_id = l.id)
     and (
       (l.kind = 'delivery_company'
         and l.created_at + make_interval(hours => public.setting_numeric('delivery.dispute_window_hours', 48)::integer) <= now()
         and not exists (select 1 from public.allocation_ledger x where x.reverses_id = l.id)
         and not exists (select 1 from public.delivery_incidents i where i.job_id = l.job_id and i.status = 'open'))
       or
       -- a refund of money that was already paid out is taken off the next settlement
       (l.kind = 'reversal' and exists (select 1 from public.delivery_settlement_items si join public.delivery_settlements st on st.id = si.settlement_id
                                         where si.ledger_id = l.reverses_id and st.status = 'paid'))
     )
$$;

create function public.delivery_company_earnings(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare earned numeric; reversed numeric; eligible numeric; settled numeric; pending numeric; win integer := public.setting_numeric('delivery.dispute_window_hours', 48)::integer;
begin
  if not (public.is_delivery_manager(p_company) or public.is_delivery_admin()) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  select coalesce(sum(amount_zmw) filter (where kind = 'delivery_company'), 0), coalesce(sum(amount_zmw) filter (where kind = 'reversal'), 0)
    into earned, reversed from public.allocation_ledger where company_id = p_company and party = 'company';
  select coalesce(sum(amount_zmw), 0) into eligible from public.delivery_eligible_rows(p_company);
  select coalesce(sum(l.amount_zmw), 0) into settled from public.delivery_settlement_items i join public.delivery_settlements s on s.id = i.settlement_id
    join public.allocation_ledger l on l.id = i.ledger_id where s.company_id = p_company and s.status = 'paid';
  select coalesce(sum(l.amount_zmw), 0) into pending from public.delivery_settlement_items i join public.delivery_settlements s on s.id = i.settlement_id
    join public.allocation_ledger l on l.id = i.ledger_id where s.company_id = p_company and s.status = 'pending';
  return jsonb_build_object('earned_zmw', earned, 'reversed_zmw', reversed, 'net_zmw', earned + reversed, 'ready_to_settle_zmw', eligible,
    'in_pending_settlement_zmw', pending, 'paid_zmw', settled, 'outstanding_zmw', earned + reversed - settled,
    'jobs_delivered', (select count(*) from public.delivery_jobs where company_id = p_company and status = 'delivered'),
    'jobs_failed', (select count(*) from public.delivery_jobs where company_id = p_company and status = 'failed'),
    'dispute_window_hours', win);
end;
$$;

create function public.delivery_settlement_create(p_company uuid) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare sid uuid; total numeric;
begin
  if not public.is_delivery_admin() then raise exception 'Only the delivery administrator can do this.' using errcode = 'insufficient_privilege'; end if;
  if not public.feature_on('delivery.settlement.enabled') then raise exception 'Settlements are switched off.' using errcode = 'check_violation'; end if;
  perform 1 from public.delivery_companies where id = p_company for update;
  if not found then raise exception 'No such company.' using errcode = 'no_data_found'; end if;
  select coalesce(sum(amount_zmw), 0) into total from public.delivery_eligible_rows(p_company);
  if total <= 0 then raise exception 'Nothing is ready to settle.' using errcode = 'check_violation'; end if;
  insert into public.delivery_settlements (company_id, total_zmw, created_by) values (p_company, total, (select auth.uid())) returning id into sid;
  insert into public.delivery_settlement_items (ledger_id, settlement_id) select id, sid from public.delivery_eligible_rows(p_company);
  perform public.delivery_audit_add(p_company, 'settlement_created', 'settlement', sid::text, jsonb_build_object('company', p_company, 'total', total));
  return sid;
end;
$$;

-- Records that the payment was made outside the app. The app does not send money.
create function public.delivery_settlement_mark_paid(p_settlement uuid, p_reference text) returns void
language plpgsql security definer set search_path = ''
as $$
declare s public.delivery_settlements; ref text := left(nullif(btrim(coalesce(p_reference, '')), ''), 120);
begin
  if not public.is_delivery_admin() then raise exception 'Only the delivery administrator can do this.' using errcode = 'insufficient_privilege'; end if;
  if not public.feature_on('delivery.settlement.enabled') then raise exception 'Settlements are switched off.' using errcode = 'check_violation'; end if;
  select * into s from public.delivery_settlements where id = p_settlement for update;
  if not found then raise exception 'No such settlement.' using errcode = 'no_data_found'; end if;
  if s.status = 'paid' then raise exception 'Already marked paid.' using errcode = 'check_violation'; end if;
  if ref is null then raise exception 'Enter the payment reference.' using errcode = 'check_violation'; end if;
  update public.delivery_settlements set status = 'paid', reference = ref, paid_by = (select auth.uid()), paid_at = now() where id = s.id;
  perform public.delivery_audit_add(s.company_id, 'settlement_paid', 'settlement', s.id::text, jsonb_build_object('company', s.company_id, 'total', s.total_zmw));
end;
$$;

create function public.delivery_settlement_list(p_company uuid default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_company is null then
    if not public.is_delivery_admin() then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  elsif not (public.is_delivery_manager(p_company) or public.is_delivery_admin()) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'company_id', s.company_id, 'total_zmw', s.total_zmw, 'status', s.status, 'reference', s.reference,
      'created_at', s.created_at, 'paid_at', s.paid_at) order by s.created_at desc) from public.delivery_settlements s where p_company is null or s.company_id = p_company), '[]');
end;
$$;

-- The seller's and buyer's view of money for one delivered order: only their own lines.
create function public.delivery_ledger_for_order(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare o public.orders; uid uuid := (select auth.uid());
begin
  select * into o from public.orders where id = p_order;
  if not found then raise exception 'No such order.' using errcode = 'no_data_found'; end if;
  if not (o.seller_id = uid or public.is_delivery_admin() or (public.has_staff_role('finance') or public.has_staff_role('tech_admin'))) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('kind', l.kind, 'amount_zmw', l.amount_zmw, 'at', l.created_at) order by l.id)
    from public.allocation_ledger l where l.order_id = p_order
      and (o.seller_id = uid and l.party = 'seller' and l.seller_id = uid or public.is_delivery_admin() or (public.has_staff_role('finance') or public.has_staff_role('tech_admin')))), '[]');
end;
$$;

revoke execute on function public.delivery_ledger_post(), public.delivery_notify_oversight(uuid, text, text, text, text),
  public.delivery_incident_open(uuid, text, text, boolean, text), public.delivery_eligible_rows(uuid),
  public.delivery_job_fail(uuid, text, text), public.delivery_job_requeue(uuid, text), public.delivery_incident_report(uuid, text, text),
  public.delivery_incident_resolve(uuid, text, text, text), public.delivery_incident_list(uuid, text), public.delivery_incident_mine(uuid),
  public.delivery_company_earnings(uuid), public.delivery_settlement_create(uuid), public.delivery_settlement_mark_paid(uuid, text),
  public.delivery_settlement_list(uuid), public.delivery_ledger_for_order(uuid) from public, anon, authenticated;
grant execute on function public.delivery_job_fail(uuid, text, text), public.delivery_job_requeue(uuid, text), public.delivery_incident_report(uuid, text, text),
  public.delivery_incident_resolve(uuid, text, text, text), public.delivery_incident_list(uuid, text), public.delivery_incident_mine(uuid),
  public.delivery_company_earnings(uuid), public.delivery_settlement_create(uuid), public.delivery_settlement_mark_paid(uuid, text),
  public.delivery_settlement_list(uuid), public.delivery_ledger_for_order(uuid) to authenticated;
