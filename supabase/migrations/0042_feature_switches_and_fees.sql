-- 0042: feature switches, and the fee ledger (commission + buyer service fee). EVERYTHING HERE IS OFF BY DEFAULT.
--
-- Why: the owner wants the money and delivery features built but dormant until three things are decided:
--   (1) who does the delivery (a partner), (2) which mobile money provider (MTN / Airtel) and its details, (3) the prices and percentages.
--
-- What this adds
--   * One place to see and flip every switch (platform_settings keys, all "0" = off), with a reason and an audit entry.
--   * Fee settings with PLACEHOLDER values (commission 4%, buyer service fee 2%). Nothing is charged while the switches are off.
--   * A ledger that RECORDS what is owed (commission by sellers, service fee by buyers). It does not move money.
--   * A fee snapshot taken when the seller confirms an order, so a later change of percentage never changes an order already agreed.
--
-- Not decided here (owner + an accountant/lawyer): the real percentages, whether a buyer service fee is a "tax" or a fee in law,
-- whether VAT or turnover tax applies to ZedMarket's own income, and how commission is collected from sellers.

insert into public.platform_settings (key, value, note) values
  ('delivery.live_tracking.enabled', '0', 'Live map tracking of deliveries. Off until a delivery partner or rider app is ready.'),
  ('delivery.partner.enabled', '0', 'Deliveries run by an outside delivery partner. Off until the partner''s details are known.'),
  ('fees.commission.enabled', '0', 'Charge sellers a commission on completed orders. Off until the percentage is decided.'),
  ('fees.commission.percent', '4', 'PLACEHOLDER. Percent of the item price owed by the seller. The owner plans 3 to 5.'),
  ('fees.buyer_service.enabled', '0', 'Charge buyers a service fee. Off until the amount is decided and legal advice is taken.'),
  ('fees.buyer_service.percent', '2', 'PLACEHOLDER. Percent of the item price charged to the buyer.'),
  ('fees.buyer_service.min_zmw', '0', 'PLACEHOLDER. Smallest buyer service fee in kwacha.'),
  ('fees.buyer_service.max_zmw', '50', 'PLACEHOLDER. Largest buyer service fee in kwacha.'),
  ('promotion.enabled', '0', 'Paid promotion of listings (promoted row on the home page). Off until the price is decided.'),
  ('ads.campaigns.enabled', '0', 'Advertising campaigns that ZedMarket runs for a seller or business. Off until priced.'),
  ('plans.enabled', '0', 'Paid seller plans (subscription). A suggestion, off until the owner decides.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- Switches
-- ---------------------------------------------------------------------------

create function public.feature_keys() returns text[]
language sql immutable set search_path = ''
as $$ select array['payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
                   'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled'] $$;

create function public.feature_on(p_key text) returns boolean
language sql stable security definer set search_path = ''
as $$ select public.setting_numeric(p_key, 0) = 1 $$;

-- The app reads this once to know what to show. Safe for everyone: it holds on/off only, no prices.
create function public.feature_flags() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_object_agg(k, public.feature_on(k)), '{}'::jsonb) from unnest(public.feature_keys()) k
$$;

create function public.feature_switches_status() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return (
    select jsonb_agg(jsonb_build_object('key', k.key, 'on', public.feature_on(k.key), 'label', k.label, 'needs', k.needs) order by k.ord)
    from (values
      (1, 'payments.enabled', 'Mobile money payments (MTN / Airtel)', 'A mobile money provider account and its technical details, plus legal review.'),
      (2, 'delivery.live_tracking.enabled', 'Live delivery tracking', 'A rider app or delivery partner that sends locations.'),
      (3, 'delivery.partner.enabled', 'Delivery partner', 'The partner''s name, how they report status, and their fees.'),
      (4, 'fees.commission.enabled', 'Seller commission', 'The percentage (planned 3 to 5), and how it is collected from sellers.'),
      (5, 'fees.buyer_service.enabled', 'Buyer service fee', 'The amount, and advice on how it must be described and taxed.'),
      (6, 'promotion.enabled', 'Paid listing promotion', 'The price per period.'),
      (7, 'ads.campaigns.enabled', 'Advertising campaigns for businesses', 'A price list and who runs the campaigns.'),
      (8, 'plans.enabled', 'Seller plans (suggested)', 'Plan names, prices and what each includes.')
    ) as k(ord, key, label, needs)
  );
end;
$$;

create function public.feature_switch_set(p_key text, p_on boolean, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_key is null or not (p_key = any (public.feature_keys())) then
    raise exception 'Unknown switch.' using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this switch.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values (p_key, case when p_on then '1'::jsonb else '0'::jsonb end)
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('feature_switch.set', 'setting', p_key, jsonb_build_object('on', p_on, 'reason', why));
end;
$$;

-- Percentages and amounts are checked here so a typo cannot charge 400% instead of 4%.
create function public.fee_setting_set(p_key text, p_value numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  maxv numeric;
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  maxv := case p_key
    when 'fees.commission.percent' then 10
    when 'fees.buyer_service.percent' then 15
    when 'fees.buyer_service.min_zmw' then 1000
    when 'fees.buyer_service.max_zmw' then 1000
    when 'promotion.price_zmw_7_days' then 10000
    else null end;
  if maxv is null then
    raise exception 'That setting cannot be changed here.' using errcode = 'check_violation';
  end if;
  if p_value is null or p_value < 0 or p_value > maxv then
    raise exception 'Enter a number from 0 to %.', maxv using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values (p_key, to_jsonb(p_value))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('fee_setting.set', 'setting', p_key, jsonb_build_object('value', p_value, 'reason', why));
end;
$$;

-- ---------------------------------------------------------------------------
-- Fee maths (one place, so the quote and the ledger can never disagree)
-- ---------------------------------------------------------------------------

-- Commission is on the ITEM price only (what the seller earns), not on the delivery fee.
create function public.fee_amounts(p_item numeric, p_commission_on boolean, p_buyer_fee_on boolean)
returns table (commission_pct numeric, commission_zmw numeric, buyer_fee_zmw numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  pct numeric := public.setting_numeric('fees.commission.percent', 4);
  bpct numeric := public.setting_numeric('fees.buyer_service.percent', 2);
  bmin numeric := public.setting_numeric('fees.buyer_service.min_zmw', 0);
  bmax numeric := public.setting_numeric('fees.buyer_service.max_zmw', 50);
begin
  commission_pct := case when p_commission_on then pct else 0 end;
  commission_zmw := case when p_commission_on then round(p_item * pct / 100, 2) else 0 end;
  buyer_fee_zmw := case when p_buyer_fee_on and p_item > 0
                        then round(least(greatest(p_item * bpct / 100, bmin), greatest(bmax, bmin)), 2) else 0 end;
  return next;
end;
$$;

create table public.order_fee_snapshots (
  order_id uuid primary key references public.orders (id) on delete cascade,
  commission_pct numeric(5, 2) not null default 0,
  commission_zmw numeric(12, 2) not null default 0 check (commission_zmw >= 0),
  buyer_fee_zmw numeric(12, 2) not null default 0 check (buyer_fee_zmw >= 0),
  created_at timestamptz not null default now()
);
alter table public.order_fee_snapshots enable row level security;
-- No grants: only the functions in this file read it.

create table public.ledger_entries (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('commission', 'buyer_fee', 'promotion', 'campaign', 'plan')),
  user_id uuid not null references public.profiles (id) on delete restrict,
  business_id uuid references public.businesses (id) on delete set null,
  order_id uuid references public.orders (id) on delete restrict,
  amount_zmw numeric(12, 2) not null check (amount_zmw >= 0),
  status text not null default 'accrued' check (status in ('accrued', 'collected', 'waived', 'voided')),
  reference text check (reference is null or char_length(reference) between 3 and 120),
  note text check (note is null or char_length(note) <= 300),
  created_at timestamptz not null default now(),
  settled_at timestamptz,
  settled_by uuid references public.profiles (id) on delete set null,
  check (status <> 'collected' or reference is not null),
  check (status in ('accrued') or settled_at is not null)
);
create unique index ledger_one_per_order_kind on public.ledger_entries (order_id, kind) where order_id is not null;
create index ledger_user_idx on public.ledger_entries (user_id, created_at desc);
create index ledger_status_idx on public.ledger_entries (status, created_at desc);
create index ledger_settled_by_idx on public.ledger_entries (settled_by);
create index ledger_business_idx on public.ledger_entries (business_id);
alter table public.ledger_entries enable row level security;
-- No grants: people read their own through my_fees(); finance through the finance_ledger functions.

-- Snapshot the fees when the seller confirms an order (only if a switch is on at that moment).
create function public.orders_fee_snapshot() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  c boolean := public.feature_on('fees.commission.enabled');
  b boolean := public.feature_on('fees.buyer_service.enabled');
  f record;
begin
  if (c or b) and new.status = 'confirmed' and old.status is distinct from 'confirmed' then
    select * into f from public.fee_amounts(new.item_price_zmw, c, b);
    insert into public.order_fee_snapshots (order_id, commission_pct, commission_zmw, buyer_fee_zmw)
    values (new.id, f.commission_pct, f.commission_zmw, f.buyer_fee_zmw)
    on conflict (order_id) do nothing;
  end if;
  return new;
end;
$$;
create trigger orders_fee_snapshot_trg after update of status on public.orders
  for each row when (old.status is distinct from new.status) execute function public.orders_fee_snapshot();

-- When an order completes, write what is owed. Nothing is collected here.
create function public.orders_fee_accrue() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  s public.order_fee_snapshots;
begin
  if new.status = 'completed' and old.status is distinct from 'completed' then
    select * into s from public.order_fee_snapshots where order_id = new.id;
    if found then
      if s.commission_zmw > 0 then
        insert into public.ledger_entries (kind, user_id, business_id, order_id, amount_zmw, note)
        values ('commission', new.seller_id, new.business_id, new.id, s.commission_zmw, s.commission_pct || '% of the item price')
        on conflict do nothing;
      end if;
      if s.buyer_fee_zmw > 0 then
        insert into public.ledger_entries (kind, user_id, order_id, amount_zmw, note)
        values ('buyer_fee', new.buyer_id, new.id, s.buyer_fee_zmw, 'Buyer service fee')
        on conflict do nothing;
      end if;
    end if;
  end if;
  return new;
end;
$$;
create trigger orders_fee_accrue_trg after update of status on public.orders
  for each row when (old.status is distinct from new.status) execute function public.orders_fee_accrue();

-- ---------------------------------------------------------------------------
-- What people see
-- ---------------------------------------------------------------------------

-- A clear price breakdown for one order, for the people on it. Shows zeros and active=false while the fees are off.
create function public.order_fee_quote(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  o public.orders;
  s public.order_fee_snapshots;
  c boolean := public.feature_on('fees.commission.enabled');
  b boolean := public.feature_on('fees.buyer_service.enabled');
  f record;
  is_buyer boolean;
  is_seller boolean;
  fixed boolean;
begin
  select * into o from public.orders where id = p_order;
  if not found then return null; end if;
  is_buyer := o.buyer_id = uid;
  is_seller := public.order_is_seller_side(o);
  if not (is_buyer or is_seller) then
    raise exception 'This is not your order.' using errcode = 'insufficient_privilege';
  end if;
  select * into s from public.order_fee_snapshots where order_id = o.id;
  fixed := found;
  if fixed then
    select s.commission_pct, s.commission_zmw, s.buyer_fee_zmw into f;
  elsif o.status in ('requested', 'confirmed') then
    select * into f from public.fee_amounts(o.item_price_zmw, c, b);
  else
    select 0::numeric as commission_pct, 0::numeric as commission_zmw, 0::numeric as buyer_fee_zmw into f;
  end if;
  if is_buyer then
    return jsonb_build_object('active', f.buyer_fee_zmw > 0, 'agreed', fixed, 'item_zmw', o.item_price_zmw,
      'delivery_fee_zmw', o.delivery_fee_zmw, 'service_fee_zmw', f.buyer_fee_zmw,
      'total_zmw', o.item_price_zmw + o.delivery_fee_zmw + f.buyer_fee_zmw);
  end if;
  return jsonb_build_object('active', f.commission_zmw > 0, 'agreed', fixed, 'item_zmw', o.item_price_zmw,
    'commission_pct', f.commission_pct, 'commission_zmw', f.commission_zmw,
    'you_keep_zmw', o.item_price_zmw - f.commission_zmw);
end;
$$;

create function public.my_fees() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'owed_zmw', coalesce(sum(amount_zmw) filter (where status = 'accrued'), 0),
    'paid_zmw', coalesce(sum(amount_zmw) filter (where status = 'collected'), 0),
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'amount_zmw', e.amount_zmw, 'status', e.status,
                'order_id', e.order_id, 'note', e.note, 'created_at', e.created_at) order by e.created_at desc)
                from (select * from public.ledger_entries where user_id = (select auth.uid()) order by created_at desc limit 50) e), '[]'))
    from public.ledger_entries where user_id = (select auth.uid())
$$;

-- ---------------------------------------------------------------------------
-- Finance staff
-- ---------------------------------------------------------------------------

create function public.finance_ledger_summary(p_days integer default 30) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('kind', kind, 'status', status, 'count', n, 'total_zmw', total) order by kind, status)
      from (select kind, status, count(*) n, sum(amount_zmw) total from public.ledger_entries
             where created_at >= now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 730))
             group by kind, status) t), '[]');
end;
$$;

create function public.finance_ledger_list(p_status text default null, p_kind text default null, p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'user_id', e.user_id, 'name', p.display_name, 'order_id', e.order_id,
             'amount_zmw', e.amount_zmw, 'status', e.status, 'reference', e.reference, 'note', e.note, 'created_at', e.created_at) order by e.created_at desc)
      from (select * from public.ledger_entries
             where (p_status is null or status = p_status) and (p_kind is null or kind = p_kind)
             order by created_at desc limit least(greatest(coalesce(p_limit, 50), 1), 200)) e
      join public.profiles p on p.id = e.user_id), '[]');
end;
$$;

create function public.finance_ledger_settle(p_entry uuid, p_status text, p_reference text, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  e public.ledger_entries;
  ref text := left(nullif(btrim(coalesce(p_reference, '')), ''), 120);
  nt text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_status not in ('collected', 'waived', 'voided') then
    raise exception 'Choose collected, waived or voided.' using errcode = 'check_violation';
  end if;
  select * into e from public.ledger_entries where id = p_entry for update;
  if not found or e.status <> 'accrued' then
    raise exception 'No open entry with that id.' using errcode = 'no_data_found';
  end if;
  if e.user_id = uid then
    raise exception 'You cannot settle your own entry.' using errcode = 'insufficient_privilege';
  end if;
  if p_status = 'collected' and (ref is null or char_length(ref) < 3) then
    raise exception 'Type the payment reference.' using errcode = 'check_violation';
  end if;
  if p_status in ('waived', 'voided') and nt is null then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  update public.ledger_entries
     set status = p_status, reference = coalesce(ref, reference), note = coalesce(nt, note), settled_at = now(), settled_by = uid
   where id = e.id;
  perform public.write_audit('ledger.' || p_status, 'ledger_entry', e.id::text,
    jsonb_build_object('kind', e.kind, 'amount_zmw', e.amount_zmw, 'reference', ref, 'note', nt));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.feature_keys(), public.feature_on(text), public.feature_flags(), public.feature_switches_status(),
  public.feature_switch_set(text, boolean, text), public.fee_setting_set(text, numeric, text),
  public.fee_amounts(numeric, boolean, boolean), public.orders_fee_snapshot(), public.orders_fee_accrue(),
  public.order_fee_quote(uuid), public.my_fees(), public.finance_ledger_summary(integer),
  public.finance_ledger_list(text, text, integer), public.finance_ledger_settle(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.feature_flags() to anon, authenticated;
grant execute on function public.feature_switches_status(), public.feature_switch_set(text, boolean, text),
  public.fee_setting_set(text, numeric, text), public.order_fee_quote(uuid), public.my_fees(),
  public.finance_ledger_summary(integer), public.finance_ledger_list(text, text, integer),
  public.finance_ledger_settle(uuid, text, text, text) to authenticated;
