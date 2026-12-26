-- 0101: delivery department, milestone 3: the three-party pricing engine. OFF unless delivery.pricing.enabled is on (see 0099).
--
-- Three beneficiaries per delivered sale: the seller (their own desired net amount), YOUcart (commission) and the delivery company
-- (delivery allocation). The delivery allocation is NEVER YOUcart revenue and commission is never mixed with it.
--
-- How a price is made (all per item, then multiplied by quantity), always on the server:
--   commission     = percent of the seller's net (business override, else seller override, else category rate, else flat setting)
--                    + fixed amount, kept between a minimum and a maximum (0 means "no limit")
--   collection price = net + commission              (a buyer who collects pays no delivery allocation)
--   delivery allocation = the rate for the destination zone and the vehicle the listing needs
--   delivery modes: buyer_pays and free_inclusive charge the buyer the allocation (free_inclusive is shown as "Free delivery" in one price);
--                   seller_sponsored takes it out of the seller's net; youcart_sponsored is paid by YOUcart out of its own pocket.
-- A sponsored delivery never reduces what the delivery company gets. The subsidy and who funds it are written down.
-- Nothing is hard-coded: every number is a setting or a rate row. Seeded settings are 0 ("not decided").
-- Old listings and orders are untouched: the engine only applies to listings that have a listing_pricing row, while the switch is on.
-- Rollback plan: switch off; no existing table was changed except one new trigger on orders (it does nothing without a listing_pricing row).

insert into public.platform_settings (key, value, note) values
  ('pricing.commission.fixed_zmw', '0', 'Fixed commission per item on top of the percent, in kwacha. 0 = none.'),
  ('pricing.commission.min_zmw', '0', 'Smallest commission per item in kwacha. 0 = no minimum.'),
  ('pricing.commission.max_zmw', '0', 'Largest commission per item in kwacha. 0 = no maximum.'),
  ('pricing.min_order_zmw', '0', 'Smallest order total in kwacha for orders priced by the engine. 0 = none.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.delivery_zones (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 60),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create unique index delivery_zone_name_idx on public.delivery_zones (lower(name));
alter table public.delivery_zones enable row level security;

create table public.delivery_zone_locations (
  location_id integer primary key references public.locations (id) on delete cascade,
  zone_id uuid not null references public.delivery_zones (id) on delete cascade
);
create index delivery_zone_locations_zone_idx on public.delivery_zone_locations (zone_id);
alter table public.delivery_zone_locations enable row level security;

create table public.delivery_rates (
  zone_id uuid not null references public.delivery_zones (id) on delete cascade,
  vehicle_type text not null check (vehicle_type in ('bicycle', 'motorbike', 'car', 'van', 'truck')),
  rate_zmw numeric(12, 2) not null check (rate_zmw >= 0 and rate_zmw <= 100000),
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (zone_id, vehicle_type)
);
create index delivery_rates_updater_idx on public.delivery_rates (updated_by);
alter table public.delivery_rates enable row level security;

create table public.pricing_overrides (
  subject_type text not null check (subject_type in ('seller', 'business')),
  subject_id uuid not null,
  commission_percent numeric(5, 2) check (commission_percent is null or (commission_percent >= 0 and commission_percent <= 10)),
  commission_fixed_zmw numeric(12, 2) check (commission_fixed_zmw is null or commission_fixed_zmw >= 0),
  commission_min_zmw numeric(12, 2) check (commission_min_zmw is null or commission_min_zmw >= 0),
  commission_max_zmw numeric(12, 2) check (commission_max_zmw is null or commission_max_zmw >= 0),
  reason text not null check (char_length(reason) between 5 and 300),
  set_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (subject_type, subject_id)
);
create index pricing_overrides_setter_idx on public.pricing_overrides (set_by);
alter table public.pricing_overrides enable row level security;

create table public.listing_pricing (
  listing_id uuid primary key references public.listings (id) on delete cascade,
  net_zmw numeric(12, 2) not null check (net_zmw > 0 and net_zmw < 100000000),
  delivery_mode text not null default 'buyer_pays' check (delivery_mode in ('buyer_pays', 'free_inclusive', 'seller_sponsored', 'youcart_sponsored')),
  vehicle_type text not null default 'motorbike' check (vehicle_type in ('bicycle', 'motorbike', 'car', 'van', 'truck')),
  updated_at timestamptz not null default now()
);
alter table public.listing_pricing enable row level security;

-- What was agreed for one order. Written once when the seller confirms, never changed (rates may change later; this stays).
create table public.order_allocations (
  order_id uuid primary key references public.orders (id) on delete restrict,
  listing_id uuid not null references public.listings (id) on delete restrict,
  seller_id uuid not null references public.profiles (id) on delete restrict,
  business_id uuid references public.businesses (id) on delete set null,
  fulfilment text not null check (fulfilment in ('collection', 'delivery')),
  quantity integer not null check (quantity >= 1),
  net_zmw numeric(12, 2) not null check (net_zmw >= 0),
  commission_zmw numeric(12, 2) not null check (commission_zmw >= 0),
  delivery_company_zmw numeric(12, 2) not null check (delivery_company_zmw >= 0),
  buyer_delivery_zmw numeric(12, 2) not null check (buyer_delivery_zmw >= 0),
  subsidy_funded_by text check (subsidy_funded_by in ('seller', 'youcart')),
  subsidy_zmw numeric(12, 2) not null default 0 check (subsidy_zmw >= 0),
  customer_total_zmw numeric(12, 2) not null check (customer_total_zmw >= 0),
  seller_receives_zmw numeric(12, 2) not null check (seller_receives_zmw >= 0),
  delivery_mode text not null,
  rules jsonb not null,
  created_at timestamptz not null default now(),
  -- The money always adds up: what the buyer pays plus what YOUcart funds out of its own pocket equals the three shares.
  check (customer_total_zmw + (case when subsidy_funded_by = 'youcart' then subsidy_zmw else 0 end)
         = seller_receives_zmw + commission_zmw + delivery_company_zmw),
  check ((subsidy_funded_by is null) = (subsidy_zmw = 0))
);
create index order_allocations_listing_idx on public.order_allocations (listing_id);
create index order_allocations_seller_idx on public.order_allocations (seller_id);
create index order_allocations_business_idx on public.order_allocations (business_id);
alter table public.order_allocations enable row level security;

create function public.immutable_row() returns trigger
language plpgsql set search_path = ''
as $$ begin raise exception 'This record cannot be changed or removed.' using errcode = 'insufficient_privilege'; end $$;
create trigger order_allocations_frozen before update or delete on public.order_allocations
  for each row execute function public.immutable_row();

-- ---------------------------------------------------------------------------
-- The calculation (pure: the same inputs always give the same answer)
-- ---------------------------------------------------------------------------

create function public.pricing_calc(
  p_net numeric, p_qty integer, p_pct numeric, p_fixed numeric, p_min numeric, p_max numeric,
  p_fulfilment text, p_rate numeric, p_mode text
) returns jsonb
language plpgsql immutable set search_path = ''
as $$
declare
  unit_commission numeric;
  commission numeric; net_total numeric; alloc numeric; buyer_delivery numeric;
  funded text; subsidy numeric := 0; seller numeric; customer numeric;
begin
  if p_net is null or p_net <= 0 or p_qty is null or p_qty < 1 then
    raise exception 'Enter a price and quantity above zero.' using errcode = 'check_violation';
  end if;
  if p_fulfilment not in ('collection', 'delivery') then
    raise exception 'Choose collection or delivery.' using errcode = 'check_violation';
  end if;
  if p_mode not in ('buyer_pays', 'free_inclusive', 'seller_sponsored', 'youcart_sponsored') then
    raise exception 'Unknown delivery mode.' using errcode = 'check_violation';
  end if;
  unit_commission := round(p_net * coalesce(p_pct, 0) / 100 + coalesce(p_fixed, 0), 2);
  unit_commission := greatest(unit_commission, coalesce(p_min, 0));
  if coalesce(p_max, 0) > 0 then unit_commission := least(unit_commission, p_max); end if;
  commission := round(unit_commission * p_qty, 2);
  net_total := round(p_net * p_qty, 2);
  alloc := case when p_fulfilment = 'delivery' then coalesce(p_rate, 0) else 0 end;
  buyer_delivery := case when p_mode in ('buyer_pays', 'free_inclusive') then alloc else 0 end;
  if p_mode = 'seller_sponsored' and alloc > 0 then funded := 'seller'; subsidy := alloc;
  elsif p_mode = 'youcart_sponsored' and alloc > 0 then funded := 'youcart'; subsidy := alloc; end if;
  seller := net_total - case when funded = 'seller' then subsidy else 0 end;
  if seller < 0 then
    raise exception 'The delivery cost is more than the seller would earn, so seller-paid delivery is not possible.' using errcode = 'check_violation';
  end if;
  customer := net_total + commission + buyer_delivery;
  return jsonb_build_object(
    'net_zmw', net_total, 'commission_zmw', commission, 'unit_commission_zmw', unit_commission,
    'collection_unit_price_zmw', p_net + unit_commission,
    'delivery_company_zmw', alloc, 'buyer_delivery_zmw', buyer_delivery,
    'subsidy_funded_by', funded, 'subsidy_zmw', subsidy,
    'customer_total_zmw', customer, 'seller_receives_zmw', seller,
    'free_delivery', alloc > 0 and p_mode <> 'buyer_pays', 'delivery_mode', p_mode);
end;
$$;

-- Which commission rule applies. Business arrangement beats seller arrangement beats category beats the flat setting, field by field.
create function public.pricing_rules_for(p_seller uuid, p_business uuid, p_category integer) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  b public.pricing_overrides;
  s public.pricing_overrides;
  cat numeric;
  pct numeric; src text;
begin
  if p_business is not null then select * into b from public.pricing_overrides where subject_type = 'business' and subject_id = p_business; end if;
  select * into s from public.pricing_overrides where subject_type = 'seller' and subject_id = p_seller;
  select r.percent into cat
    from public.categories c join public.commission_rates r on r.category_id in (c.id, c.parent_id)
   where c.id = p_category order by (r.category_id = c.id) desc limit 1;
  pct := coalesce(b.commission_percent, s.commission_percent, cat, public.setting_numeric('fees.commission.percent', 0));
  src := case when b.commission_percent is not null then 'business' when s.commission_percent is not null then 'seller'
              when cat is not null then 'category' else 'flat' end;
  return jsonb_build_object(
    'percent', pct, 'percent_source', src,
    'fixed_zmw', coalesce(b.commission_fixed_zmw, s.commission_fixed_zmw, public.setting_numeric('pricing.commission.fixed_zmw', 0)),
    'min_zmw', coalesce(b.commission_min_zmw, s.commission_min_zmw, public.setting_numeric('pricing.commission.min_zmw', 0)),
    'max_zmw', coalesce(b.commission_max_zmw, s.commission_max_zmw, public.setting_numeric('pricing.commission.max_zmw', 0)));
end;
$$;

-- Rate for a town and a vehicle (null if the town has no zone or the zone has no rate for that vehicle).
create function public.delivery_rate_for(p_location integer, p_vehicle text) returns numeric
language sql stable security definer set search_path = ''
as $$
  select r.rate_zmw from public.delivery_zone_locations zl
    join public.delivery_zones z on z.id = zl.zone_id and z.active
    join public.delivery_rates r on r.zone_id = z.id and r.vehicle_type = p_vehicle
   where zl.location_id = p_location
$$;

-- ---------------------------------------------------------------------------
-- What a seller or business sees before publishing
-- ---------------------------------------------------------------------------

create function public.pricing_preview(p_net numeric, p_category integer, p_business uuid, p_mode text, p_location integer default null,
                                       p_vehicle text default 'motorbike') returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  rules jsonb;
  rate numeric;
  collect jsonb;
  deliver jsonb;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('delivery.pricing.enabled') then
    raise exception 'The new pricing is not switched on yet.' using errcode = 'check_violation';
  end if;
  if p_business is not null and not public.is_business_member(p_business) then
    raise exception 'This is not your business.' using errcode = 'insufficient_privilege';
  end if;
  perform public.enforce_rate_limit('pricing_preview', 120, 60);
  rules := public.pricing_rules_for(uid, p_business, p_category);
  collect := public.pricing_calc(p_net, 1, (rules ->> 'percent')::numeric, (rules ->> 'fixed_zmw')::numeric, (rules ->> 'min_zmw')::numeric,
                                 (rules ->> 'max_zmw')::numeric, 'collection', 0, p_mode);
  rate := case when p_location is null then null else public.delivery_rate_for(p_location, p_vehicle) end;
  if rate is not null then
    deliver := public.pricing_calc(p_net, 1, (rules ->> 'percent')::numeric, (rules ->> 'fixed_zmw')::numeric, (rules ->> 'min_zmw')::numeric,
                                   (rules ->> 'max_zmw')::numeric, 'delivery', rate, p_mode);
  end if;
  return jsonb_build_object('rules', rules, 'collection', collect, 'delivery', deliver,
    'delivery_available', rate is not null);
end;
$$;

-- Publish with the engine: the seller states the net; the server sets the listing's public (collection) price.
create function public.listing_pricing_set(p_listing uuid, p_net numeric, p_mode text, p_vehicle text default 'motorbike') returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  l public.listings;
  rules jsonb;
  calc jsonb;
begin
  if not public.feature_on('delivery.pricing.enabled') then
    raise exception 'The new pricing is not switched on yet.' using errcode = 'check_violation';
  end if;
  select * into l from public.listings where id = p_listing for update;
  if not found or not (l.seller_id = uid or (l.business_id is not null and public.is_business_member(l.business_id))) then
    raise exception 'This is not your listing.' using errcode = 'insufficient_privilege';
  end if;
  if p_vehicle not in ('bicycle', 'motorbike', 'car', 'van', 'truck') then
    raise exception 'Choose the vehicle size this item needs.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('pricing_listing_set', 60, 60);
  rules := public.pricing_rules_for(l.seller_id, l.business_id, l.category_id);
  calc := public.pricing_calc(p_net, 1, (rules ->> 'percent')::numeric, (rules ->> 'fixed_zmw')::numeric, (rules ->> 'min_zmw')::numeric,
                              (rules ->> 'max_zmw')::numeric, 'collection', 0, p_mode);
  insert into public.listing_pricing (listing_id, net_zmw, delivery_mode, vehicle_type) values (l.id, round(p_net, 2), p_mode, p_vehicle)
  on conflict (listing_id) do update set net_zmw = excluded.net_zmw, delivery_mode = excluded.delivery_mode,
                                         vehicle_type = excluded.vehicle_type, updated_at = now();
  update public.listings set price_zmw = (calc ->> 'collection_unit_price_zmw')::numeric where id = l.id;
  return calc;
end;
$$;

-- ---------------------------------------------------------------------------
-- Orders: when the seller confirms, the server prices the order and writes the snapshot.
-- The seller can no longer type the delivery fee for such an order; the engine sets it.
-- ---------------------------------------------------------------------------

create function public.orders_pricing_apply() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  lp public.listing_pricing;
  l public.listings;
  rules jsonb;
  rate numeric;
  calc jsonb;
  qty integer := new.quantity;
  minimum numeric := public.setting_numeric('pricing.min_order_zmw', 0);
begin
  if not (new.status = 'confirmed' and old.status is distinct from 'confirmed') then return new; end if;
  if not public.feature_on('delivery.pricing.enabled') then return new; end if;
  select * into lp from public.listing_pricing where listing_id = new.listing_id;
  if not found then return new; end if;
  select * into l from public.listings where id = new.listing_id;
  rules := public.pricing_rules_for(new.seller_id, new.business_id, l.category_id);
  if new.fulfilment = 'delivery' then
    if new.delivery_location_id is null then
      raise exception 'The delivery town is missing, so the delivery price cannot be worked out.' using errcode = 'check_violation';
    end if;
    rate := public.delivery_rate_for(new.delivery_location_id, lp.vehicle_type);
    if rate is null then
      raise exception 'We do not deliver to that town yet.' using errcode = 'check_violation';
    end if;
  end if;
  calc := public.pricing_calc(lp.net_zmw, qty, (rules ->> 'percent')::numeric, (rules ->> 'fixed_zmw')::numeric, (rules ->> 'min_zmw')::numeric,
                              (rules ->> 'max_zmw')::numeric, new.fulfilment::text, rate, lp.delivery_mode);
  if new.item_price_zmw is distinct from (calc ->> 'collection_unit_price_zmw')::numeric then
    raise exception 'The price changed after this order was placed. Ask the buyer to order again.' using errcode = 'check_violation';
  end if;
  if (calc ->> 'customer_total_zmw')::numeric < minimum then
    raise exception 'The smallest order is K%.', minimum using errcode = 'check_violation';
  end if;
  new.delivery_fee_zmw := (calc ->> 'buyer_delivery_zmw')::numeric;
  insert into public.order_allocations (order_id, listing_id, seller_id, business_id, fulfilment, quantity, net_zmw, commission_zmw,
      delivery_company_zmw, buyer_delivery_zmw, subsidy_funded_by, subsidy_zmw, customer_total_zmw, seller_receives_zmw, delivery_mode, rules)
  values (new.id, new.listing_id, new.seller_id, new.business_id, new.fulfilment::text, qty, (calc ->> 'net_zmw')::numeric,
      (calc ->> 'commission_zmw')::numeric, (calc ->> 'delivery_company_zmw')::numeric, (calc ->> 'buyer_delivery_zmw')::numeric,
      calc ->> 'subsidy_funded_by', (calc ->> 'subsidy_zmw')::numeric, (calc ->> 'customer_total_zmw')::numeric,
      (calc ->> 'seller_receives_zmw')::numeric, lp.delivery_mode,
      rules || jsonb_build_object('delivery_rate_zmw', rate, 'vehicle_type', lp.vehicle_type, 'net_unit_zmw', lp.net_zmw));
  return new;
end;
$$;
create trigger orders_a_pricing_apply before update of status on public.orders
  for each row when (new.status = 'confirmed' and old.status is distinct from 'confirmed') execute function public.orders_pricing_apply();

-- The older fee snapshot must not also charge commission on an order the engine priced (the commission is already in the price).
create function public.orders_pricing_drop_legacy_fee() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if exists (select 1 from public.order_allocations a where a.order_id = new.id) then
    delete from public.order_fee_snapshots where order_id = new.id;
  end if;
  return new;
end;
$$;
create trigger orders_zz_pricing_drop_legacy after update of status on public.orders
  for each row when (new.status = 'confirmed' and old.status is distinct from 'confirmed') execute function public.orders_pricing_drop_legacy_fee();

-- What the buyer and the seller may see of an order's allocation (the buyer sees the total and delivery only).
create function public.order_allocation_view(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  a public.order_allocations;
  o public.orders;
begin
  select * into o from public.orders where id = p_order;
  if not found then return null; end if;
  select * into a from public.order_allocations where order_id = p_order;
  if not found then return null; end if;
  if o.buyer_id = uid then
    return jsonb_build_object('customer_total_zmw', a.customer_total_zmw, 'buyer_delivery_zmw', a.buyer_delivery_zmw,
      'free_delivery', a.delivery_company_zmw > 0 and a.delivery_mode <> 'buyer_pays');
  end if;
  if public.order_is_seller_side(o) then
    return jsonb_build_object('net_zmw', a.net_zmw, 'commission_zmw', a.commission_zmw, 'delivery_allocation_zmw', a.delivery_company_zmw,
      'subsidy_funded_by', a.subsidy_funded_by, 'subsidy_zmw', a.subsidy_zmw, 'customer_total_zmw', a.customer_total_zmw,
      'seller_receives_zmw', a.seller_receives_zmw);
  end if;
  if public.is_delivery_admin() or public.has_staff_role('finance') then
    return to_jsonb(a);
  end if;
  raise exception 'This is not your order.' using errcode = 'insufficient_privilege';
end;
$$;

-- ---------------------------------------------------------------------------
-- Rates, zones and rules (who may change what)
-- ---------------------------------------------------------------------------

create function public.delivery_zone_save(p_zone uuid, p_name text, p_active boolean) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare nm text := nullif(btrim(coalesce(p_name, '')), ''); zid uuid;
begin
  if not public.is_delivery_admin() then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if nm is null or char_length(nm) not between 2 and 60 then raise exception 'Enter a zone name.' using errcode = 'check_violation'; end if;
  if p_zone is null then
    insert into public.delivery_zones (name, active) values (nm, coalesce(p_active, true)) returning id into zid;
  else
    update public.delivery_zones set name = nm, active = coalesce(p_active, active) where id = p_zone returning id into zid;
    if zid is null then raise exception 'No such zone.' using errcode = 'no_data_found'; end if;
  end if;
  perform public.delivery_audit_add(null, 'zone.save', 'zone', zid::text, jsonb_build_object('name', nm, 'active', p_active));
  return zid;
end;
$$;

create function public.delivery_zone_set_locations(p_zone uuid, p_locations integer[]) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_delivery_admin() then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if not exists (select 1 from public.delivery_zones where id = p_zone) then raise exception 'No such zone.' using errcode = 'no_data_found'; end if;
  delete from public.delivery_zone_locations where zone_id = p_zone;
  insert into public.delivery_zone_locations (location_id, zone_id)
    select l.id, p_zone from public.locations l where l.id = any (coalesce(p_locations, '{}'))
  on conflict (location_id) do update set zone_id = excluded.zone_id;
  perform public.delivery_audit_add(null, 'zone.locations', 'zone', p_zone::text, jsonb_build_object('count', coalesce(array_length(p_locations, 1), 0)));
end;
$$;

create function public.delivery_rate_set(p_zone uuid, p_vehicle text, p_rate numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.is_delivery_admin() then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if why is null or char_length(why) < 5 then raise exception 'Say why you are changing this rate.' using errcode = 'check_violation'; end if;
  if p_rate is null or p_rate < 0 or p_rate > 100000 then raise exception 'Enter a rate from 0 to 100000.' using errcode = 'check_violation'; end if;
  if p_vehicle not in ('bicycle', 'motorbike', 'car', 'van', 'truck') or not exists (select 1 from public.delivery_zones where id = p_zone) then
    raise exception 'Unknown zone or vehicle.' using errcode = 'check_violation';
  end if;
  insert into public.delivery_rates (zone_id, vehicle_type, rate_zmw, updated_by) values (p_zone, p_vehicle, round(p_rate, 2), (select auth.uid()))
  on conflict (zone_id, vehicle_type) do update set rate_zmw = excluded.rate_zmw, updated_by = excluded.updated_by, updated_at = now();
  perform public.delivery_audit_add(null, 'rate.set', 'zone', p_zone::text, jsonb_build_object('vehicle', p_vehicle, 'rate', p_rate, 'reason', why));
  perform public.write_audit('delivery_rate.set', 'zone', p_zone::text, jsonb_build_object('vehicle', p_vehicle, 'rate', p_rate, 'reason', why));
end;
$$;

-- Commission rules belong to YOUcart's own income: technical admin only.
create function public.pricing_setting_set(p_key text, p_value numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if p_key not in ('pricing.commission.fixed_zmw', 'pricing.commission.min_zmw', 'pricing.commission.max_zmw', 'pricing.min_order_zmw') then
    raise exception 'That setting cannot be changed here.' using errcode = 'check_violation';
  end if;
  if p_value is null or p_value < 0 or p_value > 100000 then raise exception 'Enter a number from 0 to 100000.' using errcode = 'check_violation'; end if;
  if why is null or char_length(why) < 5 then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  insert into public.platform_settings (key, value) values (p_key, to_jsonb(round(p_value, 2)))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('pricing_setting.set', 'setting', p_key, jsonb_build_object('value', p_value, 'reason', why));
end;
$$;

create function public.pricing_override_set(p_type text, p_subject uuid, p_percent numeric, p_fixed numeric, p_min numeric, p_max numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  if p_type not in ('seller', 'business') then raise exception 'Choose seller or business.' using errcode = 'check_violation'; end if;
  if why is null or char_length(why) < 5 then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  if (p_type = 'seller' and not exists (select 1 from public.profiles where id = p_subject))
     or (p_type = 'business' and not exists (select 1 from public.businesses where id = p_subject)) then
    raise exception 'No such seller or business.' using errcode = 'no_data_found';
  end if;
  insert into public.pricing_overrides (subject_type, subject_id, commission_percent, commission_fixed_zmw, commission_min_zmw, commission_max_zmw, reason, set_by)
  values (p_type, p_subject, p_percent, p_fixed, p_min, p_max, why, (select auth.uid()))
  on conflict (subject_type, subject_id) do update set commission_percent = excluded.commission_percent,
    commission_fixed_zmw = excluded.commission_fixed_zmw, commission_min_zmw = excluded.commission_min_zmw,
    commission_max_zmw = excluded.commission_max_zmw, reason = excluded.reason, set_by = excluded.set_by, updated_at = now();
  perform public.write_audit('pricing_override.set', p_type, p_subject::text,
    jsonb_build_object('percent', p_percent, 'fixed', p_fixed, 'min', p_min, 'max', p_max, 'reason', why));
end;
$$;

create function public.delivery_pricing_overview() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.is_delivery_admin() or public.has_staff_role('finance') or public.has_staff_role('tech_admin')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'zones', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'name', z.name, 'active', z.active,
        'locations', (select count(*) from public.delivery_zone_locations zl where zl.zone_id = z.id),
        'rates', coalesce((select jsonb_object_agg(r.vehicle_type, r.rate_zmw) from public.delivery_rates r where r.zone_id = z.id), '{}'::jsonb)) order by z.name)
       from public.delivery_zones z), '[]'),
    'settings', jsonb_build_object('percent', public.setting_numeric('fees.commission.percent', 0),
       'fixed_zmw', public.setting_numeric('pricing.commission.fixed_zmw', 0), 'min_zmw', public.setting_numeric('pricing.commission.min_zmw', 0),
       'max_zmw', public.setting_numeric('pricing.commission.max_zmw', 0), 'min_order_zmw', public.setting_numeric('pricing.min_order_zmw', 0)));
end;
$$;

revoke execute on function public.immutable_row(), public.pricing_calc(numeric, integer, numeric, numeric, numeric, numeric, text, numeric, text),
  public.pricing_rules_for(uuid, uuid, integer), public.delivery_rate_for(integer, text),
  public.pricing_preview(numeric, integer, uuid, text, integer, text), public.listing_pricing_set(uuid, numeric, text, text),
  public.orders_pricing_apply(), public.orders_pricing_drop_legacy_fee(), public.order_allocation_view(uuid),
  public.delivery_zone_save(uuid, text, boolean), public.delivery_zone_set_locations(uuid, integer[]),
  public.delivery_rate_set(uuid, text, numeric, text), public.pricing_setting_set(text, numeric, text),
  public.pricing_override_set(text, uuid, numeric, numeric, numeric, numeric, text), public.delivery_pricing_overview()
  from public, anon, authenticated;
grant execute on function public.pricing_preview(numeric, integer, uuid, text, integer, text), public.listing_pricing_set(uuid, numeric, text, text),
  public.order_allocation_view(uuid), public.delivery_zone_save(uuid, text, boolean), public.delivery_zone_set_locations(uuid, integer[]),
  public.delivery_rate_set(uuid, text, numeric, text), public.pricing_setting_set(text, numeric, text),
  public.pricing_override_set(text, uuid, numeric, numeric, numeric, numeric, text), public.delivery_pricing_overview() to authenticated;
