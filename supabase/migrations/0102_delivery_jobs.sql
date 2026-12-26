-- 0102: delivery department, milestone 4: delivery jobs, assignment, accept/reject, reassignment, cancellation, tracking.
-- OFF unless delivery.department.enabled AND delivery.pricing.enabled are on (a job needs the frozen allocation so the
-- company's pay is known). The older own-rider flow (table `deliveries`) is not touched.
--
-- Life of a job:  unassigned -> claimed (a company took it) -> offered (a driver was picked) -> accepted -> collected -> in_transit -> delivered
--                 at any point before collection: cancelled. After collection a problem becomes "failed" (milestone 6).
-- Collection, hand-over and delivery steps are done with secret PINs and QR codes in milestone 5; this milestone stops at "accepted".
-- Rollback plan: leave the switches off. Nothing else refers to these tables.

insert into public.platform_settings (key, value, note) values
  ('delivery.assignment.require_accept', '1', 'Drivers must accept an assignment (1). Set 0 to accept automatically.'),
  ('delivery.assignment.offer_minutes', '30', 'How long a driver has to answer an offer before the manager is told.')
on conflict (key) do nothing;

create table public.delivery_jobs (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders (id) on delete restrict,
  seller_id uuid not null references public.profiles (id) on delete restrict,
  buyer_id uuid not null references public.profiles (id) on delete restrict,
  company_id uuid references public.delivery_companies (id) on delete restrict,
  driver_id uuid references public.delivery_company_drivers (id) on delete restrict,
  status text not null default 'unassigned'
    check (status in ('unassigned', 'claimed', 'offered', 'accepted', 'collected', 'in_transit', 'delivered', 'failed', 'cancelled')),
  vehicle_type text not null check (vehicle_type in ('bicycle', 'motorbike', 'car', 'van', 'truck')),
  pickup_location_id integer references public.locations (id),
  drop_location_id integer not null references public.locations (id),
  pickup_note text check (pickup_note is null or char_length(pickup_note) <= 300),
  drop_address text not null,
  item_title text not null,
  company_allocation_zmw numeric(12, 2) not null check (company_allocation_zmw >= 0),
  attempts integer not null default 0,
  cancel_reason text check (cancel_reason is null or char_length(cancel_reason) <= 300),
  offered_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((status = 'unassigned') = (company_id is null) or status in ('cancelled', 'failed')),
  check (status not in ('offered', 'accepted', 'collected', 'in_transit', 'delivered') or driver_id is not null)
);
create unique index delivery_job_one_open_per_order on public.delivery_jobs (order_id)
  where status not in ('cancelled', 'failed', 'delivered');
create index delivery_job_company_idx on public.delivery_jobs (company_id, status);
create index delivery_job_driver_idx on public.delivery_jobs (driver_id, status);
create index delivery_job_seller_idx on public.delivery_jobs (seller_id);
create index delivery_job_buyer_idx on public.delivery_jobs (buyer_id);
create index delivery_job_status_idx on public.delivery_jobs (status, drop_location_id);
create index delivery_job_pickup_idx on public.delivery_jobs (pickup_location_id);
create index delivery_job_drop_idx on public.delivery_jobs (drop_location_id);
alter table public.delivery_jobs enable row level security;

-- Every change, who made it and when (append-only).
create table public.delivery_job_events (
  id bigint generated always as identity primary key,
  job_id uuid not null references public.delivery_jobs (id) on delete cascade,
  actor_id uuid references public.profiles (id) on delete set null,
  actor_kind text not null check (actor_kind in ('seller', 'buyer', 'manager', 'driver', 'admin', 'system')),
  event text not null check (char_length(event) between 3 and 60),
  from_status text,
  to_status text,
  note text check (note is null or char_length(note) <= 300),
  created_at timestamptz not null default now()
);
create index delivery_job_events_job_idx on public.delivery_job_events (job_id, id);
create index delivery_job_events_actor_idx on public.delivery_job_events (actor_id);
alter table public.delivery_job_events enable row level security;
create trigger delivery_job_events_frozen before update or delete on public.delivery_job_events
  for each row execute function public.immutable_row();

create function public.delivery_vehicle_rank(p_vehicle text) returns integer
language sql immutable set search_path = ''
as $$ select case p_vehicle when 'bicycle' then 1 when 'motorbike' then 2 when 'car' then 3 when 'van' then 4 when 'truck' then 5 else 0 end $$;

create function public.delivery_job_log(p_job uuid, p_kind text, p_event text, p_from text, p_to text, p_note text default null) returns void
language sql security definer set search_path = ''
as $$
  insert into public.delivery_job_events (job_id, actor_id, actor_kind, event, from_status, to_status, note)
  values (p_job, (select auth.uid()), p_kind, p_event, p_from, p_to, left(p_note, 300));
$$;

-- Internal: every status change goes through here, so it is always timestamped and attributed.
create function public.delivery_job_move(p_job uuid, p_to text, p_kind text, p_event text, p_note text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare old_status text;
begin
  select status into old_status from public.delivery_jobs where id = p_job for update;
  update public.delivery_jobs set status = p_to, updated_at = now() where id = p_job;
  insert into public.delivery_job_events (job_id, actor_id, actor_kind, event, from_status, to_status, note)
  values (p_job, (select auth.uid()), p_kind, p_event, old_status, p_to, left(p_note, 300));
end;
$$;

-- ---------------------------------------------------------------------------
-- A job appears when the engine has priced a confirmed delivery order
-- ---------------------------------------------------------------------------

create function public.delivery_job_create_from_allocation() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  o public.orders; l public.listings; lp public.listing_pricing; jid uuid; mgr record;
begin
  if new.fulfilment <> 'delivery' or not public.feature_on('delivery.department.enabled') then return new; end if;
  select * into o from public.orders where id = new.order_id;
  select * into l from public.listings where id = new.listing_id;
  select * into lp from public.listing_pricing where listing_id = new.listing_id;
  insert into public.delivery_jobs (order_id, seller_id, buyer_id, vehicle_type, pickup_location_id, drop_location_id, drop_address, item_title, company_allocation_zmw)
  values (o.id, o.seller_id, o.buyer_id, lp.vehicle_type, l.location_id, o.delivery_location_id, coalesce(o.delivery_address, ''), o.item_title, new.delivery_company_zmw)
  returning id into jid;
  insert into public.delivery_job_events (job_id, actor_id, actor_kind, event, to_status) values (jid, o.seller_id, 'seller', 'job created', 'unassigned');
  for mgr in
    select distinct m.user_id from public.delivery_company_members m
      join public.delivery_companies c on c.id = m.company_id and c.status = 'approved'
      join public.delivery_company_areas a on a.company_id = c.id and a.location_id = o.delivery_location_id
      join public.delivery_company_vehicles v on v.company_id = c.id and public.delivery_vehicle_rank(v.vehicle_type) >= public.delivery_vehicle_rank(lp.vehicle_type)
  loop
    perform public.notify(mgr.user_id, 'account', 'delivery_job_available', 'New delivery available', 'A delivery in your area is waiting for a company.', '/delivery-company', 'delivery_job_available:' || jid || ':' || mgr.user_id);
  end loop;
  return new;
end;
$$;
create trigger order_allocations_make_job after insert on public.order_allocations
  for each row execute function public.delivery_job_create_from_allocation();

-- ---------------------------------------------------------------------------
-- Company side
-- ---------------------------------------------------------------------------

-- Jobs a company could take: in an area it serves, with a vehicle it has. No names, phones or street details.
create function public.delivery_job_available(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'item_title', j.item_title, 'vehicle_type', j.vehicle_type,
            'pickup_town', public.location_label(j.pickup_location_id), 'drop_town', public.location_label(j.drop_location_id),
            'allocation_zmw', j.company_allocation_zmw, 'created_at', j.created_at) order by j.created_at)
    from (select * from public.delivery_jobs j where j.status = 'unassigned'
            and exists (select 1 from public.delivery_company_areas a where a.company_id = p_company and a.location_id = j.drop_location_id)
            and exists (select 1 from public.delivery_company_vehicles v where v.company_id = p_company
                          and public.delivery_vehicle_rank(v.vehicle_type) >= public.delivery_vehicle_rank(j.vehicle_type))
            order by created_at limit 100) j), '[]');
end;
$$;

create function public.delivery_job_claim(p_job uuid, p_company uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs;
begin
  if not public.is_delivery_manager(p_company) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found or j.status <> 'unassigned' then
    raise exception 'That delivery was already taken or is no longer available.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.delivery_company_areas a where a.company_id = p_company and a.location_id = j.drop_location_id)
     or not exists (select 1 from public.delivery_company_vehicles v where v.company_id = p_company
                      and public.delivery_vehicle_rank(v.vehicle_type) >= public.delivery_vehicle_rank(j.vehicle_type)) then
    raise exception 'Your company does not serve that area or vehicle size.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_job_claim', 120, 60);
  update public.delivery_jobs set company_id = p_company, status = 'claimed', updated_at = now() where id = j.id;
  perform public.delivery_job_log(j.id, 'manager', 'company took the job', 'unassigned', 'claimed');
  perform public.delivery_audit_add(p_company, 'job.claim', 'job', j.id::text, '{}');
  perform public.notify(j.seller_id, 'orders', 'delivery_company_found', 'A delivery company took your delivery', 'A driver will be assigned soon.', '/orders', 'delivery_claimed:' || j.id);
end;
$$;

create function public.delivery_job_assign(p_job uuid, p_driver uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  j public.delivery_jobs; d public.delivery_company_drivers; auto boolean := public.setting_numeric('delivery.assignment.require_accept', 1) = 0;
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found or j.company_id is null or not public.is_delivery_manager(j.company_id) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if j.status <> 'claimed' then
    raise exception 'A driver can only be assigned to a job your company has taken and nobody is on yet.' using errcode = 'check_violation';
  end if;
  select * into d from public.delivery_company_drivers where id = p_driver for update;
  if not found or d.company_id <> j.company_id or d.status <> 'approved' then
    raise exception 'Choose an approved driver from your company.' using errcode = 'check_violation';
  end if;
  if d.availability <> 'available' then
    raise exception 'That driver is not available right now.' using errcode = 'check_violation';
  end if;
  if public.delivery_vehicle_rank(d.vehicle_type) < public.delivery_vehicle_rank(j.vehicle_type) then
    raise exception 'That driver''s vehicle is too small for this package.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.delivery_driver_areas a where a.driver_id = d.id and a.location_id = j.drop_location_id) then
    raise exception 'That driver does not work in the delivery area.' using errcode = 'check_violation';
  end if;
  update public.delivery_jobs set driver_id = d.id, offered_at = now() where id = j.id;
  if auto then
    update public.delivery_company_drivers set availability = 'busy' where id = d.id;
    perform public.delivery_job_move(j.id, 'accepted', 'manager', 'assigned (automatic accept)');
  else
    perform public.delivery_job_move(j.id, 'offered', 'manager', 'driver offered the job');
  end if;
  perform public.delivery_audit_add(j.company_id, 'job.assign', 'job', j.id::text, jsonb_build_object('driver', d.id));
  perform public.notify(d.user_id, 'account', 'delivery_assigned', 'New delivery assignment', j.item_title || ' to ' || public.location_label(j.drop_location_id) || '.', '/delivery-driver', 'delivery_assigned:' || j.id || ':' || d.id);
end;
$$;

create function public.delivery_job_reassign(p_job uuid, p_driver uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  j public.delivery_jobs; d public.delivery_company_drivers; old public.delivery_company_drivers;
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found or j.company_id is null or not public.is_delivery_manager(j.company_id) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if j.status not in ('offered', 'accepted') then
    raise exception 'A job can only be moved to another driver before the package is collected.' using errcode = 'check_violation';
  end if;
  if why is null then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  select * into d from public.delivery_company_drivers where id = p_driver for update;
  if not found or d.company_id <> j.company_id or d.status <> 'approved' or d.availability <> 'available' or d.id = j.driver_id then
    raise exception 'Choose a different approved, available driver from your company.' using errcode = 'check_violation';
  end if;
  if public.delivery_vehicle_rank(d.vehicle_type) < public.delivery_vehicle_rank(j.vehicle_type)
     or not exists (select 1 from public.delivery_driver_areas a where a.driver_id = d.id and a.location_id = j.drop_location_id) then
    raise exception 'That driver cannot take this job (vehicle size or area).' using errcode = 'check_violation';
  end if;
  select * into old from public.delivery_company_drivers where id = j.driver_id for update;
  update public.delivery_company_drivers set availability = case when status = 'approved' then 'available' else 'offline' end where id = old.id;
  update public.delivery_jobs set driver_id = d.id, offered_at = now() where id = j.id;
  perform public.delivery_job_move(j.id, 'offered', 'manager', 'reassigned', why);
  perform public.delivery_audit_add(j.company_id, 'job.reassign', 'job', j.id::text, jsonb_build_object('from', old.id, 'to', d.id, 'reason', why));
  perform public.notify(old.user_id, 'account', 'delivery_reassigned', 'Delivery reassigned', 'The delivery was given to another driver.', '/delivery-driver', 'delivery_reassigned:' || j.id || ':' || old.id);
  perform public.notify(d.user_id, 'account', 'delivery_assigned', 'New delivery assignment', j.item_title || ' to ' || public.location_label(j.drop_location_id) || '.', '/delivery-driver', 'delivery_assigned:' || j.id || ':' || d.id);
end;
$$;

-- Driver answers an offer. Rejecting returns the job to the company's queue.
create function public.delivery_job_respond(p_job uuid, p_accept boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  j public.delivery_jobs; d public.delivery_company_drivers; mgr record;
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  select * into d from public.delivery_company_drivers where user_id = (select auth.uid()) and status = 'approved';
  if not found or j.driver_id is distinct from d.id or j.status <> 'offered' then
    raise exception 'That offer is not yours or is no longer open.' using errcode = 'insufficient_privilege';
  end if;
  perform public.enforce_rate_limit('delivery_job_respond', 120, 60);
  if p_accept then
    update public.delivery_company_drivers set availability = 'busy' where id = d.id;
    perform public.delivery_job_move(j.id, 'accepted', 'driver', 'driver accepted');
    perform public.notify(j.seller_id, 'orders', 'delivery_driver_assigned', 'A driver is on the way to collect', 'Have the package ready.', '/orders', 'delivery_accepted:' || j.id);
    perform public.notify(j.buyer_id, 'orders', 'delivery_driver_assigned', 'A driver was assigned to your order', 'You can follow the delivery in your order.', '/orders', 'delivery_accepted_buyer:' || j.id);
  else
    if why is null then raise exception 'Say why you cannot take it.' using errcode = 'check_violation'; end if;
    update public.delivery_jobs set driver_id = null, status = 'claimed', updated_at = now() where id = j.id;
    perform public.delivery_job_log(j.id, 'driver', 'driver rejected', 'offered', 'claimed', why);
    for mgr in select user_id from public.delivery_company_members where company_id = j.company_id loop
      perform public.notify(mgr.user_id, 'account', 'delivery_rejected', 'Driver said no', d.full_name || ' rejected a delivery: ' || why, '/delivery-company', 'delivery_rejected:' || j.id || ':' || extract(epoch from now())::bigint);
    end loop;
  end if;
end;
$$;

create function public.delivery_job_cancel(p_job uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  j public.delivery_jobs; why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300); kind text; d public.delivery_company_drivers;
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found then raise exception 'No such delivery.' using errcode = 'no_data_found'; end if;
  kind := case when j.company_id is not null and public.is_delivery_manager(j.company_id) then 'manager'
               when public.is_delivery_admin() then 'admin' end;
  if kind is null then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if j.status not in ('unassigned', 'claimed', 'offered', 'accepted') then
    raise exception 'It is too late to cancel: the package was already collected.' using errcode = 'check_violation';
  end if;
  if why is null then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  if j.driver_id is not null then
    update public.delivery_company_drivers set availability = case when status = 'approved' then 'available' else 'offline' end where id = j.driver_id returning * into d;
    perform public.notify(d.user_id, 'account', 'delivery_cancelled', 'Delivery cancelled', 'This delivery was cancelled: ' || why, '/delivery-driver', 'delivery_cancelled:' || j.id || ':' || d.id);
  end if;
  update public.delivery_jobs set cancel_reason = why where id = j.id;
  perform public.delivery_job_move(j.id, 'cancelled', kind, 'job cancelled', why);
  perform public.delivery_audit_add(j.company_id, 'job.cancel', 'job', j.id::text, jsonb_build_object('reason', why));
  perform public.notify(j.seller_id, 'orders', 'delivery_cancelled', 'Delivery cancelled', why, '/orders', 'delivery_cancelled:' || j.id);
  perform public.notify(j.buyer_id, 'orders', 'delivery_cancelled', 'Delivery cancelled', why, '/orders', 'delivery_cancelled_buyer:' || j.id);
end;
$$;

-- The manager's list: filters by status, driver and drop-off town; limited to their own company.
create function public.delivery_job_company_list(p_company uuid, p_status text default null, p_driver uuid default null,
                                                  p_location integer default null, p_from timestamptz default null, p_to timestamptz default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'status', j.status, 'item_title', j.item_title, 'driver_id', j.driver_id,
            'drop_town', public.location_label(j.drop_location_id), 'allocation_zmw', j.company_allocation_zmw, 'created_at', j.created_at,
            'updated_at', j.updated_at) order by j.created_at desc)
    from (select * from public.delivery_jobs where company_id = p_company and (p_status is null or status = p_status)
            and (p_driver is null or driver_id = p_driver) and (p_location is null or drop_location_id = p_location)
            and (p_from is null or created_at >= p_from) and (p_to is null or created_at <= p_to)
            order by created_at desc limit 200) j), '[]');
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver side: only the jobs on this driver, and only what is needed
-- ---------------------------------------------------------------------------

create function public.delivery_job_driver_list() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when not public.feature_on('delivery.department.enabled') then '[]'::jsonb else coalesce((
    select jsonb_agg(jsonb_build_object('id', j.id, 'status', j.status, 'item_title', j.item_title,
        'pickup_town', public.location_label(j.pickup_location_id), 'pickup_note', j.pickup_note,
        'drop_town', public.location_label(j.drop_location_id),
        -- the street address of the drop-off is shown only once the driver has accepted
        'drop_address', case when j.status in ('accepted', 'collected', 'in_transit') then j.drop_address end,
        'buyer_first_name', case when j.status in ('accepted', 'collected', 'in_transit') then (select split_part(p.display_name, ' ', 1) from public.profiles p where p.id = j.buyer_id) end,
        'allocation_zmw', j.company_allocation_zmw, 'created_at', j.created_at) order by j.created_at desc)
      from public.delivery_jobs j join public.delivery_company_drivers d on d.id = j.driver_id
     where d.user_id = (select auth.uid()) and j.status in ('offered', 'accepted', 'collected', 'in_transit')), '[]') end
$$;

create function public.delivery_job_driver_history() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'status', j.status, 'item_title', j.item_title,
        'drop_town', public.location_label(j.drop_location_id), 'allocation_zmw', j.company_allocation_zmw, 'updated_at', j.updated_at) order by j.updated_at desc)
      from (select j.* from public.delivery_jobs j join public.delivery_company_drivers d on d.id = j.driver_id
             where d.user_id = (select auth.uid()) and j.status in ('delivered', 'failed', 'cancelled') order by j.updated_at desc limit 100) j), '[]')
$$;

-- ---------------------------------------------------------------------------
-- Buyer and seller tracking (no driver phone, no private details)
-- ---------------------------------------------------------------------------

create function public.delivery_job_track(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid()); j public.delivery_jobs; o public.orders;
begin
  select * into o from public.orders where id = p_order;
  if not found then return null; end if;
  if not (o.buyer_id = uid or public.order_is_seller_side(o)) then
    raise exception 'This is not your order.' using errcode = 'insufficient_privilege';
  end if;
  select * into j from public.delivery_jobs where order_id = p_order order by created_at desc limit 1;
  if not found then return null; end if;
  return jsonb_build_object('job_id', j.id, 'status', j.status, 'vehicle_type', j.vehicle_type,
    'driver_first_name', (select split_part(d.full_name, ' ', 1) from public.delivery_company_drivers d where d.id = j.driver_id and j.status in ('accepted', 'collected', 'in_transit', 'delivered')),
    'company_name', (select c.name from public.delivery_companies c where c.id = j.company_id),
    'events', coalesce((select jsonb_agg(jsonb_build_object('at', e.created_at, 'event', e.event, 'to_status', e.to_status) order by e.id)
                          from public.delivery_job_events e where e.job_id = j.id), '[]'));
end;
$$;

create function public.delivery_job_set_pickup_note(p_job uuid, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; o public.orders;
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  select * into o from public.orders where id = j.order_id;
  if not found or not public.order_is_seller_side(o) then raise exception 'This is not your order.' using errcode = 'insufficient_privilege'; end if;
  if j.status in ('collected', 'in_transit', 'delivered', 'failed', 'cancelled') then raise exception 'Too late to change the pickup note.' using errcode = 'check_violation'; end if;
  update public.delivery_jobs set pickup_note = left(nullif(btrim(coalesce(p_note, '')), ''), 300), updated_at = now() where id = j.id;
end;
$$;

create function public.delivery_job_events_list(p_job uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare j public.delivery_jobs;
begin
  select * into j from public.delivery_jobs where id = p_job;
  if not found or not (public.is_delivery_admin() or (j.company_id is not null and public.is_delivery_manager(j.company_id))) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', e.created_at, 'actor_kind', e.actor_kind, 'actor_id', e.actor_id, 'event', e.event,
           'from', e.from_status, 'to', e.to_status, 'note', e.note) order by e.id) from public.delivery_job_events e where e.job_id = j.id), '[]');
end;
$$;

revoke execute on function public.delivery_vehicle_rank(text), public.delivery_job_log(uuid, text, text, text, text, text), public.delivery_job_move(uuid, text, text, text, text),
  public.delivery_job_create_from_allocation(), public.delivery_job_available(uuid), public.delivery_job_claim(uuid, uuid),
  public.delivery_job_assign(uuid, uuid), public.delivery_job_reassign(uuid, uuid, text), public.delivery_job_respond(uuid, boolean, text),
  public.delivery_job_cancel(uuid, text), public.delivery_job_company_list(uuid, text, uuid, integer, timestamptz, timestamptz),
  public.delivery_job_driver_list(), public.delivery_job_driver_history(), public.delivery_job_track(uuid),
  public.delivery_job_set_pickup_note(uuid, text), public.delivery_job_events_list(uuid) from public, anon, authenticated;
grant execute on function public.delivery_job_available(uuid), public.delivery_job_claim(uuid, uuid), public.delivery_job_assign(uuid, uuid),
  public.delivery_job_reassign(uuid, uuid, text), public.delivery_job_respond(uuid, boolean, text), public.delivery_job_cancel(uuid, text),
  public.delivery_job_company_list(uuid, text, uuid, integer, timestamptz, timestamptz), public.delivery_job_driver_list(),
  public.delivery_job_driver_history(), public.delivery_job_track(uuid), public.delivery_job_set_pickup_note(uuid, text),
  public.delivery_job_events_list(uuid) to authenticated;
