-- 0044: paid promotion switch, advertising campaigns run by ZedMarket, and seller plans (a suggested 4th income stream).
-- ALL OFF BY DEFAULT (switches from 0042). Payment is still arranged by hand and typed in as a reference when staff approve,
-- exactly like 0040, because no mobile money provider is connected. Every approved payment is written to the ledger from 0042.
--
-- 1. Paid listing promotion (0040) now follows the "promotion.enabled" switch, and records its income in the ledger.
-- 2. Ad campaigns: a seller or business asks ZedMarket to advertise for them. Staff reply with a price, the seller accepts, staff
--    start it after payment. What the advertising actually is (posts, banners, messages) is decided between the two people.
-- 3. Seller plans: a monthly plan with perks. SUGGESTION ONLY: the perks are text. Nothing else in the app changes for a subscriber
--    until the owner decides what each perk really does.

insert into public.platform_settings (key, value, note) values
  ('ads.max_open_campaigns', '3', 'How many campaign requests one person can have open at once. Starter value.')
on conflict (key) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Promotion follows its switch and feeds the ledger
-- ---------------------------------------------------------------------------

create or replace function public.promoted_listings_now(p_limit integer default 10)
returns setof public.public_listings
language sql stable security definer set search_path = ''
as $$
  select pl.*
    from public.public_listings pl
    join public.promoted_listings p on p.listing_id = pl.id
   where public.feature_on('promotion.enabled')
     and p.starts_at <= now() and p.ends_at > now()
   order by p.starts_at desc, pl.id
   limit least(greatest(coalesce(p_limit, 10), 1), 30);
$$;

create or replace function public.promotion_request(p_listing uuid, p_days integer) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  l public.listings;
  price numeric;
  new_id uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('promotion.enabled') then
    raise exception 'Promotion is not available yet.' using errcode = 'check_violation';
  end if;
  select * into l from public.listings where id = p_listing;
  if not found or not public.promotion_can_manage(l) then
    raise exception 'That listing was not found.' using errcode = 'no_data_found';
  end if;
  if p_days not in (7, 14, 30) then
    raise exception 'Choose 7, 14 or 30 days.' using errcode = 'check_violation';
  end if;
  if l.status <> 'active' or l.moderation_status <> 'approved' then
    raise exception 'Only an active listing that has been approved can be promoted.' using errcode = 'check_violation';
  end if;
  if (select count(*) from public.promotion_requests r where r.requested_by = uid and r.status = 'requested')
       >= public.setting_numeric('promotion.max_open_requests', 3) then
    raise exception 'You already have the most promotion requests waiting. Wait for a decision first.' using errcode = 'check_violation';
  end if;
  price := (public.promotion_prices() ->> case p_days when 7 then 'd7' when 14 then 'd14' else 'd30' end)::numeric;
  begin
    insert into public.promotion_requests (listing_id, requested_by, days, price_zmw) values (l.id, uid, p_days, price) returning id into new_id;
  exception when unique_violation then
    raise exception 'This listing already has a promotion request waiting.' using errcode = 'check_violation';
  end;
  return new_id;
end;
$$;

create function public.promotion_ledger() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.status = 'approved' and old.status is distinct from 'approved' and new.price_zmw > 0 then
    insert into public.ledger_entries (kind, user_id, amount_zmw, status, reference, note, settled_at, settled_by)
    values ('promotion', new.requested_by, new.price_zmw, 'collected', new.payment_reference,
            'Promotion ' || new.days || ' days', now(), new.decided_by);
  end if;
  return new;
end;
$$;
create trigger promotion_ledger_trg after update of status on public.promotion_requests
  for each row execute function public.promotion_ledger();
revoke execute on function public.promotion_ledger() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 2. Ad campaigns
-- ---------------------------------------------------------------------------

create table public.ad_campaigns (
  id uuid primary key default gen_random_uuid(),
  requested_by uuid not null references public.profiles (id) on delete cascade,
  business_id uuid references public.businesses (id) on delete set null,
  title text not null check (char_length(title) between 3 and 80),
  brief text not null check (char_length(brief) between 10 and 1000),
  days integer not null check (days in (7, 14, 30)),
  status text not null default 'requested'
    check (status in ('requested', 'quoted', 'accepted', 'active', 'finished', 'rejected', 'cancelled')),
  quote_zmw numeric(12, 2) check (quote_zmw is null or quote_zmw >= 0),
  staff_note text check (staff_note is null or char_length(staff_note) <= 300),
  payment_reference text check (payment_reference is null or char_length(payment_reference) between 3 and 120),
  decided_by uuid references public.profiles (id) on delete set null,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (status not in ('quoted', 'accepted', 'active', 'finished') or quote_zmw is not null),
  check (status not in ('active', 'finished') or (payment_reference is not null and starts_at is not null and ends_at is not null))
);
create index ad_campaigns_user_idx on public.ad_campaigns (requested_by, created_at desc);
create index ad_campaigns_status_idx on public.ad_campaigns (status, created_at desc);
create index ad_campaigns_business_idx on public.ad_campaigns (business_id);
create index ad_campaigns_decided_idx on public.ad_campaigns (decided_by);
alter table public.ad_campaigns enable row level security;
-- No grants: only the functions below.

create function public.ad_campaign_request(p_business uuid, p_title text, p_brief text, p_days integer) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  new_id uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('ads.campaigns.enabled') then
    raise exception 'Advertising campaigns are not available yet.' using errcode = 'check_violation';
  end if;
  if p_business is not null and not public.business_can(p_business, 'manage_listings') then
    raise exception 'You cannot advertise for that business.' using errcode = 'insufficient_privilege';
  end if;
  if p_days not in (7, 14, 30) then
    raise exception 'Choose 7, 14 or 30 days.' using errcode = 'check_violation';
  end if;
  if char_length(btrim(coalesce(p_title, ''))) not between 3 and 80 or char_length(btrim(coalesce(p_brief, ''))) not between 10 and 1000 then
    raise exception 'Give a title (3 to 80 characters) and say what you want advertised (10 to 1000 characters).' using errcode = 'check_violation';
  end if;
  if (select count(*) from public.ad_campaigns c where c.requested_by = uid and c.status in ('requested', 'quoted', 'accepted'))
       >= public.setting_numeric('ads.max_open_campaigns', 3) then
    raise exception 'You already have the most campaign requests open. Wait for a decision first.' using errcode = 'check_violation';
  end if;
  insert into public.ad_campaigns (requested_by, business_id, title, brief, days)
  values (uid, p_business, btrim(p_title), btrim(p_brief), p_days) returning id into new_id;
  return new_id;
end;
$$;

create function public.ad_campaign_my() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'brief', c.brief, 'days', c.days, 'status', c.status,
    'quote_zmw', c.quote_zmw, 'staff_note', c.staff_note, 'starts_at', c.starts_at, 'ends_at', c.ends_at, 'created_at', c.created_at)
    order by c.created_at desc), '[]')
  from (select * from public.ad_campaigns where requested_by = (select auth.uid()) order by created_at desc limit 30) c
$$;

create function public.ad_campaign_accept(p_campaign uuid, p_accept boolean) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  c public.ad_campaigns;
begin
  select * into c from public.ad_campaigns where id = p_campaign and requested_by = (select auth.uid()) for update;
  if not found or c.status <> 'quoted' then
    raise exception 'No quoted campaign with that id.' using errcode = 'no_data_found';
  end if;
  update public.ad_campaigns set status = case when p_accept then 'accepted' else 'cancelled' end, updated_at = now() where id = c.id;
end;
$$;

create function public.ad_campaign_cancel(p_campaign uuid) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  update public.ad_campaigns set status = 'cancelled', updated_at = now()
   where id = p_campaign and requested_by = (select auth.uid()) and status in ('requested', 'quoted', 'accepted');
  if not found then
    raise exception 'That campaign cannot be cancelled.' using errcode = 'no_data_found';
  end if;
end;
$$;

create function public.ad_staff_can() returns boolean
language sql stable security definer set search_path = ''
as $$ select public.has_staff_role('moderator') or public.has_staff_role('finance') $$;

create function public.ad_campaign_queue() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.ad_staff_can() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'title', c.title, 'brief', c.brief, 'days', c.days, 'status', c.status,
      'quote_zmw', c.quote_zmw, 'staff_note', c.staff_note, 'requested_by', c.requested_by, 'name', p.display_name,
      'business_id', c.business_id, 'ends_at', c.ends_at, 'created_at', c.created_at) order by c.created_at)
      from (select * from public.ad_campaigns where status in ('requested', 'quoted', 'accepted', 'active') order by created_at limit 100) c
      join public.profiles p on p.id = c.requested_by), '[]');
end;
$$;

-- Staff step: one function moves a campaign along, so every step is checked and audited in one place.
--   quote    : requested -> quoted (needs a price)
--   reject   : requested/quoted -> rejected (needs a reason)
--   activate : accepted -> active (needs the payment reference; starts the clock)
--   finish   : active -> finished
create function public.ad_campaign_staff_step(p_campaign uuid, p_step text, p_price numeric, p_text text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  c public.ad_campaigns;
  tx text := left(nullif(btrim(coalesce(p_text, '')), ''), 300);
begin
  if not public.ad_staff_can() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into c from public.ad_campaigns where id = p_campaign for update;
  if not found then
    raise exception 'Campaign not found.' using errcode = 'no_data_found';
  end if;
  if c.requested_by = uid then
    raise exception 'You cannot decide your own campaign.' using errcode = 'insufficient_privilege';
  end if;

  if p_step = 'quote' and c.status = 'requested' then
    if p_price is null or p_price < 0 or p_price > 1000000 then
      raise exception 'Enter a price.' using errcode = 'check_violation';
    end if;
    update public.ad_campaigns set status = 'quoted', quote_zmw = round(p_price, 2), staff_note = tx, decided_by = uid, updated_at = now() where id = c.id;
    perform public.notify(c.requested_by, 'business', 'campaign_quoted', 'Your advertising quote is ready',
      'Open your campaign to see the price and accept it.', '/promote/campaigns', 'campaign_quoted:' || c.id);
  elsif p_step = 'reject' and c.status in ('requested', 'quoted') then
    if tx is null then
      raise exception 'Say why.' using errcode = 'check_violation';
    end if;
    update public.ad_campaigns set status = 'rejected', staff_note = tx, decided_by = uid, updated_at = now() where id = c.id;
    perform public.notify(c.requested_by, 'business', 'campaign_rejected', 'Campaign request not accepted', left(tx, 200),
      '/promote/campaigns', 'campaign_rejected:' || c.id);
  elsif p_step = 'activate' and c.status = 'accepted' then
    if tx is null or char_length(tx) < 3 then
      raise exception 'Type the payment reference.' using errcode = 'check_violation';
    end if;
    update public.ad_campaigns
       set status = 'active', payment_reference = tx, starts_at = now(), ends_at = now() + make_interval(days => c.days),
           decided_by = uid, updated_at = now()
     where id = c.id;
    if c.quote_zmw > 0 then
      insert into public.ledger_entries (kind, user_id, business_id, amount_zmw, status, reference, note, settled_at, settled_by)
      values ('campaign', c.requested_by, c.business_id, c.quote_zmw, 'collected', tx, left('Campaign: ' || c.title, 300), now(), uid);
    end if;
    perform public.notify(c.requested_by, 'business', 'campaign_active', 'Your campaign has started', c.title,
      '/promote/campaigns', 'campaign_active:' || c.id);
  elsif p_step = 'finish' and c.status = 'active' then
    update public.ad_campaigns set status = 'finished', updated_at = now() where id = c.id;
  else
    raise exception 'That step is not allowed for a campaign that is "%".', c.status using errcode = 'check_violation';
  end if;
  perform public.write_audit('ad_campaign.' || p_step, 'ad_campaign', c.id::text, jsonb_build_object('price', p_price, 'text', tx));
end;
$$;

-- ---------------------------------------------------------------------------
-- 3. Seller plans (suggestion)
-- ---------------------------------------------------------------------------

create table public.seller_plans (
  code text primary key check (code ~ '^[a-z0-9_]{3,30}$'),
  name text not null check (char_length(name) between 3 and 60),
  price_zmw_month numeric(12, 2) not null check (price_zmw_month >= 0),
  perks jsonb not null default '[]',
  active boolean not null default false
);
alter table public.seller_plans enable row level security;

create table public.seller_plan_subscriptions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  business_id uuid references public.businesses (id) on delete set null,
  plan_code text not null references public.seller_plans (code) on delete restrict,
  months integer not null check (months between 1 and 12),
  price_zmw numeric(12, 2) not null check (price_zmw >= 0),
  status text not null default 'requested' check (status in ('requested', 'active', 'rejected', 'cancelled')),
  payment_reference text check (payment_reference is null or char_length(payment_reference) between 3 and 120),
  decision_note text check (decision_note is null or char_length(decision_note) <= 300),
  decided_by uuid references public.profiles (id) on delete set null,
  starts_at timestamptz,
  ends_at timestamptz,
  created_at timestamptz not null default now(),
  check (status <> 'active' or (payment_reference is not null and starts_at is not null and ends_at is not null))
);
create unique index seller_plan_one_open on public.seller_plan_subscriptions (user_id) where status = 'requested';
create index seller_plan_user_idx on public.seller_plan_subscriptions (user_id, created_at desc);
create index seller_plan_code_idx on public.seller_plan_subscriptions (plan_code);
create index seller_plan_business_idx on public.seller_plan_subscriptions (business_id);
create index seller_plan_decided_idx on public.seller_plan_subscriptions (decided_by);
alter table public.seller_plan_subscriptions enable row level security;

-- A placeholder plan, inactive until the owner sets real details.
insert into public.seller_plans (code, name, price_zmw_month, perks, active) values
  ('business_plus', 'Business Plus (placeholder)', 100,
   '["Priority in search results among similar listings","A free 7-day promotion each month","Extra photos per listing","Business Plus badge"]', false)
on conflict (code) do nothing;

create function public.seller_plans_list() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when public.feature_on('plans.enabled')
    then coalesce((select jsonb_agg(jsonb_build_object('code', code, 'name', name, 'price_zmw_month', price_zmw_month, 'perks', perks) order by price_zmw_month)
                     from public.seller_plans where active), '[]')
    else '[]'::jsonb end
$$;

create function public.seller_plan_request(p_code text, p_months integer, p_business uuid default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  pl public.seller_plans;
  new_id uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('plans.enabled') then
    raise exception 'Seller plans are not available yet.' using errcode = 'check_violation';
  end if;
  select * into pl from public.seller_plans where code = p_code and active;
  if not found then
    raise exception 'That plan was not found.' using errcode = 'no_data_found';
  end if;
  if p_months is null or p_months not between 1 and 12 then
    raise exception 'Choose 1 to 12 months.' using errcode = 'check_violation';
  end if;
  if p_business is not null and not public.business_can(p_business, 'manage_listings') then
    raise exception 'You cannot subscribe for that business.' using errcode = 'insufficient_privilege';
  end if;
  begin
    insert into public.seller_plan_subscriptions (user_id, business_id, plan_code, months, price_zmw)
    values (uid, p_business, pl.code, p_months, pl.price_zmw_month * p_months) returning id into new_id;
  exception when unique_violation then
    raise exception 'You already have a plan request waiting.' using errcode = 'check_violation';
  end;
  return new_id;
end;
$$;

create function public.seller_plan_my() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', s.id, 'plan_code', s.plan_code, 'name', p.name, 'months', s.months,
    'price_zmw', s.price_zmw, 'status', s.status, 'decision_note', s.decision_note, 'ends_at', s.ends_at, 'created_at', s.created_at)
    order by s.created_at desc), '[]')
  from (select * from public.seller_plan_subscriptions where user_id = (select auth.uid()) order by created_at desc limit 20) s
  join public.seller_plans p on p.code = s.plan_code
$$;

create function public.seller_plan_cancel(p_id uuid) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  update public.seller_plan_subscriptions set status = 'cancelled' where id = p_id and user_id = (select auth.uid()) and status = 'requested';
  if not found then
    raise exception 'No waiting request with that id.' using errcode = 'no_data_found';
  end if;
end;
$$;

create function public.seller_plan_queue() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', s.id, 'user_id', s.user_id, 'name', pr.display_name, 'plan', p.name, 'months', s.months,
      'price_zmw', s.price_zmw, 'created_at', s.created_at) order by s.created_at)
      from public.seller_plan_subscriptions s join public.seller_plans p on p.code = s.plan_code
      join public.profiles pr on pr.id = s.user_id where s.status = 'requested'), '[]');
end;
$$;

create function public.seller_plan_decide(p_id uuid, p_approve boolean, p_text text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  s public.seller_plan_subscriptions;
  tx text := left(nullif(btrim(coalesce(p_text, '')), ''), 300);
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into s from public.seller_plan_subscriptions where id = p_id and status = 'requested' for update;
  if not found then
    raise exception 'No waiting request with that id.' using errcode = 'no_data_found';
  end if;
  if s.user_id = uid then
    raise exception 'You cannot decide your own request.' using errcode = 'insufficient_privilege';
  end if;
  if p_approve then
    if tx is null or char_length(tx) < 3 then
      raise exception 'Type the payment reference before approving.' using errcode = 'check_violation';
    end if;
    update public.seller_plan_subscriptions
       set status = 'active', payment_reference = tx, decided_by = uid, starts_at = now(), ends_at = now() + make_interval(days => 30 * s.months)
     where id = s.id;
    if s.price_zmw > 0 then
      insert into public.ledger_entries (kind, user_id, business_id, amount_zmw, status, reference, note, settled_at, settled_by)
      values ('plan', s.user_id, s.business_id, s.price_zmw, 'collected', tx, 'Plan ' || s.plan_code || ' x ' || s.months || ' month(s)', now(), uid);
    end if;
    perform public.notify(s.user_id, 'business', 'plan_active', 'Your plan is active', 'Thank you. Your plan runs for ' || s.months || ' month(s).',
      '/settings', 'plan_active:' || s.id);
  else
    if tx is null then
      raise exception 'Say why.' using errcode = 'check_violation';
    end if;
    update public.seller_plan_subscriptions set status = 'rejected', decision_note = tx, decided_by = uid where id = s.id;
    perform public.notify(s.user_id, 'business', 'plan_rejected', 'Plan request not approved', left(tx, 200), '/settings', 'plan_rejected:' || s.id);
  end if;
  perform public.write_audit(case when p_approve then 'seller_plan.approved' else 'seller_plan.rejected' end, 'seller_plan', s.id::text,
    jsonb_build_object('plan', s.plan_code, 'months', s.months, 'note', tx));
end;
$$;

create function public.seller_plan_upsert(p_code text, p_name text, p_price numeric, p_perks jsonb, p_active boolean) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_price is null or p_price < 0 or p_price > 100000 or jsonb_typeof(coalesce(p_perks, '[]'::jsonb)) <> 'array' then
    raise exception 'Check the price and the list of perks.' using errcode = 'check_violation';
  end if;
  insert into public.seller_plans (code, name, price_zmw_month, perks, active)
  values (p_code, p_name, p_price, coalesce(p_perks, '[]'::jsonb), coalesce(p_active, false))
  on conflict (code) do update set name = excluded.name, price_zmw_month = excluded.price_zmw_month, perks = excluded.perks, active = excluded.active;
  perform public.write_audit('seller_plan.upsert', 'seller_plan', p_code, jsonb_build_object('price', p_price, 'active', p_active));
end;
$$;

revoke execute on function public.ad_campaign_request(uuid, text, text, integer), public.ad_campaign_my(), public.ad_campaign_accept(uuid, boolean),
  public.ad_campaign_cancel(uuid), public.ad_staff_can(), public.ad_campaign_queue(), public.ad_campaign_staff_step(uuid, text, numeric, text),
  public.seller_plans_list(), public.seller_plan_request(text, integer, uuid), public.seller_plan_my(), public.seller_plan_cancel(uuid),
  public.seller_plan_queue(), public.seller_plan_decide(uuid, boolean, text), public.seller_plan_upsert(text, text, numeric, jsonb, boolean)
  from public, anon, authenticated;
grant execute on function public.ad_campaign_request(uuid, text, text, integer), public.ad_campaign_my(), public.ad_campaign_accept(uuid, boolean),
  public.ad_campaign_cancel(uuid), public.ad_staff_can(), public.ad_campaign_queue(), public.ad_campaign_staff_step(uuid, text, numeric, text),
  public.seller_plans_list(), public.seller_plan_request(text, integer, uuid), public.seller_plan_my(), public.seller_plan_cancel(uuid),
  public.seller_plan_queue(), public.seller_plan_decide(uuid, boolean, text), public.seller_plan_upsert(text, text, numeric, jsonb, boolean)
  to authenticated;
