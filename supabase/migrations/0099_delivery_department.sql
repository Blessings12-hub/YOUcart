-- 0099: delivery department, milestone 1. EVERYTHING IS OFF BY DEFAULT.
--
-- Adds, separate from ordinary staff roles:
--   * a delivery administrator (appointed by a technical admin, never by themselves),
--   * delivery companies that apply, wait for approval, and are run by managers,
--   * an append-only delivery audit log,
--   * three new switches: delivery.department.enabled, delivery.pricing.enabled, delivery.settlement.enabled.
-- All tables are closed (no direct rights). Everything goes through the functions below, which check the switch, the caller and the company.
-- Rollback plan: nothing else depends on these tables yet; leave the switches off and the feature is invisible. A later migration may drop them.

insert into public.platform_settings (key, value, note) values
  ('delivery.department.enabled', '0', 'Delivery companies, drivers and jobs. Off until decisions and legal review are done.'),
  ('delivery.pricing.enabled', '0', 'Three-party pricing (seller, YOUcart, delivery company). Off until rates and accountant review are done.'),
  ('delivery.settlement.enabled', '0', 'Delivery company settlement. Off until the payment provider and a lawyer approve it in writing.')
on conflict (key) do nothing;

create or replace function public.feature_keys() returns text[]
language sql immutable set search_path = ''
as $$ select array['payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
                   'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled', 'auth.phone.enabled',
                   'sms.verification.enabled', 'delivery.department.enabled', 'delivery.pricing.enabled', 'delivery.settlement.enabled']
          || (select array_agg(public.region_key(p)) from unnest(public.region_provinces()) p) $$;

create or replace function public.feature_switches_status() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return (
    select jsonb_agg(jsonb_build_object('key', k.key, 'on', public.feature_on(k.key), 'label', k.label, 'needs', k.needs) order by k.ord)
    from (
      select * from (values
        (1, 'payments.enabled', 'Mobile money payments (MTN / Airtel)', 'A mobile money provider account and its technical details, plus legal review.'),
        (2, 'delivery.live_tracking.enabled', 'Live delivery tracking', 'A rider app or delivery partner that sends locations.'),
        (3, 'delivery.partner.enabled', 'Delivery partner', 'The partner''s name, how they report status, and their fees.'),
        (4, 'fees.commission.enabled', 'Seller commission', 'The percentage (planned 3 to 5), and how it is collected from sellers.'),
        (5, 'fees.buyer_service.enabled', 'Buyer service fee', 'The amount, and advice on how it must be described and taxed.'),
        (6, 'promotion.enabled', 'Paid listing promotion', 'The price per period.'),
        (7, 'ads.campaigns.enabled', 'Advertising campaigns for businesses', 'A price list and who runs the campaigns.'),
        (8, 'plans.enabled', 'Seller plans (suggested)', 'Plan names, prices and what each includes.'),
        (9, 'auth.phone.enabled', 'Create an account and sign in with a phone number', 'Phone sign-in turned on in Supabase with "confirm phone" OFF. Numbers are not confirmed by text until the next switch is on.'),
        (10, 'sms.verification.enabled', 'Confirm phone numbers by text message', 'A text message company chosen and connected to Supabase, and a price per SMS you accept. Keep OFF until then.')
      ) as v(ord, key, label, needs)
      union all
      select 10 + t.o::int, public.region_key(t.p), t.p || ' province',
             'Someone to answer sellers and buyers there, delivery that works there, and its towns checked on the map.'
      from unnest(public.region_provinces()) with ordinality as t(p, o)
      union all
      select * from (values
        (101, 'delivery.department.enabled', 'Delivery department (companies, drivers, jobs)', 'Your decisions in docs/DELIVERY_PLAN.md, a lawyer''s review of driver data and contracts, and phone testing on the TEST project.'),
        (102, 'delivery.pricing.enabled', 'Three-party pricing (seller, YOUcart, delivery company)', 'Delivery rates and commission rules entered by the delivery administrator, and an accountant''s review.'),
        (103, 'delivery.settlement.enabled', 'Delivery company settlement', 'Written confirmation from the payment provider and your lawyer. Keep OFF until then.')
      ) as v2(ord, key, label, needs)
    ) k
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table public.delivery_admins (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  appointed_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
alter table public.delivery_admins enable row level security;

create table public.delivery_companies (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 2 and 80),
  phone text not null check (char_length(phone) between 7 and 20),
  email text check (email is null or char_length(email) <= 120),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'suspended')),
  status_note text check (status_note is null or char_length(status_note) <= 300),
  created_by uuid not null references public.profiles (id) on delete restrict,
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index delivery_company_name_idx on public.delivery_companies (lower(name));
create index delivery_company_status_idx on public.delivery_companies (status, created_at desc);
create index delivery_company_creator_idx on public.delivery_companies (created_by);
create index delivery_company_reviewer_idx on public.delivery_companies (reviewed_by);
alter table public.delivery_companies enable row level security;

create table public.delivery_company_members (
  company_id uuid not null references public.delivery_companies (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  role text not null default 'manager' check (role in ('manager')),
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create index delivery_member_user_idx on public.delivery_company_members (user_id);
alter table public.delivery_company_members enable row level security;

create table public.delivery_audit (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles (id) on delete set null,
  company_id uuid references public.delivery_companies (id) on delete set null,
  action text not null check (char_length(action) between 3 and 80),
  target_type text not null,
  target_id text,
  metadata jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index delivery_audit_company_idx on public.delivery_audit (company_id, created_at desc);
create index delivery_audit_actor_idx on public.delivery_audit (actor_id);
alter table public.delivery_audit enable row level security;

-- The audit log can only grow: nobody, not even a function, may change or remove a row.
create function public.delivery_audit_frozen() returns trigger
language plpgsql set search_path = ''
as $$ begin raise exception 'The delivery audit log cannot be changed.' using errcode = 'insufficient_privilege'; end $$;
create trigger delivery_audit_no_update before update or delete on public.delivery_audit
  for each row execute function public.delivery_audit_frozen();

-- ---------------------------------------------------------------------------
-- Who is who (all need the switch to be on, except the staff appointing a delivery admin)
-- ---------------------------------------------------------------------------

create function public.is_delivery_admin() returns boolean
language sql stable security definer set search_path = ''
as $$
  select public.feature_on('delivery.department.enabled')
     and exists (select 1 from public.delivery_admins a where a.user_id = (select auth.uid()))
     and coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
$$;

create function public.is_delivery_manager(p_company uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select public.feature_on('delivery.department.enabled')
     and exists (select 1 from public.delivery_company_members m
                  join public.delivery_companies c on c.id = m.company_id
                 where m.company_id = p_company and m.user_id = (select auth.uid()) and m.role = 'manager' and c.status = 'approved')
$$;

create function public.delivery_audit_add(p_company uuid, p_action text, p_type text, p_target text, p_meta jsonb default '{}') returns void
language sql security definer set search_path = ''
as $$
  insert into public.delivery_audit (actor_id, company_id, action, target_type, target_id, metadata)
  values ((select auth.uid()), p_company, p_action, p_type, p_target, coalesce(p_meta, '{}'));
$$;

-- ---------------------------------------------------------------------------
-- Delivery administrator (appointed by a technical admin, not by themselves)
-- ---------------------------------------------------------------------------

create function public.delivery_admin_grant(p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_user = (select auth.uid()) then
    raise exception 'You cannot appoint yourself.' using errcode = 'insufficient_privilege';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'No such person.' using errcode = 'no_data_found';
  end if;
  insert into public.delivery_admins (user_id, appointed_by) values (p_user, (select auth.uid())) on conflict do nothing;
  perform public.write_audit('delivery_admin.grant', 'user', p_user::text, jsonb_build_object('reason', why));
  perform public.delivery_audit_add(null, 'delivery_admin.grant', 'user', p_user::text, jsonb_build_object('reason', why));
end;
$$;

create function public.delivery_admin_revoke(p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  delete from public.delivery_admins where user_id = p_user;
  perform public.write_audit('delivery_admin.revoke', 'user', p_user::text, jsonb_build_object('reason', why));
  perform public.delivery_audit_add(null, 'delivery_admin.revoke', 'user', p_user::text, jsonb_build_object('reason', why));
end;
$$;

-- ---------------------------------------------------------------------------
-- Companies
-- ---------------------------------------------------------------------------

-- Anyone signed in can apply. The applicant becomes the first manager once approved (they are recorded now, but the company is pending).
create function public.delivery_company_apply(p_name text, p_phone text, p_email text default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  nm text := nullif(btrim(coalesce(p_name, '')), '');
  ph text := nullif(btrim(coalesce(p_phone, '')), '');
  em text := nullif(btrim(coalesce(p_email, '')), '');
  new_id uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('delivery.department.enabled') then
    raise exception 'Delivery companies are not open yet.' using errcode = 'check_violation';
  end if;
  if nm is null or char_length(nm) not between 2 and 80 then
    raise exception 'Enter the company name (2 to 80 characters).' using errcode = 'check_violation';
  end if;
  if ph is null or char_length(ph) not between 7 and 20 then
    raise exception 'Enter a phone number.' using errcode = 'check_violation';
  end if;
  if em is not null and char_length(em) > 120 then
    raise exception 'The email is too long.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_company_apply', 3, 1440);
  if exists (select 1 from public.delivery_companies where lower(name) = lower(nm)) then
    raise exception 'A company with that name already exists.' using errcode = 'unique_violation';
  end if;
  insert into public.delivery_companies (name, phone, email, created_by) values (nm, ph, em, uid) returning id into new_id;
  insert into public.delivery_company_members (company_id, user_id, role) values (new_id, uid, 'manager');
  perform public.delivery_audit_add(new_id, 'company.apply', 'company', new_id::text, jsonb_build_object('name', nm));
  return new_id;
end;
$$;

-- Approve, reject, suspend or reactivate. Delivery administrators only.
create function public.delivery_company_review(p_company uuid, p_decision text, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  c public.delivery_companies;
  nt text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
  new_status text;
begin
  if not public.is_delivery_admin() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  new_status := case p_decision when 'approve' then 'approved' when 'reject' then 'rejected' when 'suspend' then 'suspended'
                                 when 'reactivate' then 'approved' else null end;
  if new_status is null then
    raise exception 'Choose approve, reject, suspend or reactivate.' using errcode = 'check_violation';
  end if;
  if p_decision <> 'approve' and p_decision <> 'reactivate' and nt is null then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  select * into c from public.delivery_companies where id = p_company for update;
  if not found then
    raise exception 'No such company.' using errcode = 'no_data_found';
  end if;
  if (p_decision = 'approve' and c.status <> 'pending') or (p_decision = 'reactivate' and c.status <> 'suspended')
     or (p_decision = 'suspend' and c.status <> 'approved') or (p_decision = 'reject' and c.status <> 'pending') then
    raise exception 'That is not possible while the company is "%".', c.status using errcode = 'check_violation';
  end if;
  update public.delivery_companies set status = new_status, status_note = nt, reviewed_by = (select auth.uid()), reviewed_at = now()
   where id = c.id;
  perform public.delivery_audit_add(c.id, 'company.' || p_decision, 'company', c.id::text, jsonb_build_object('note', nt));
  perform public.notify(c.created_by, 'account', 'delivery_company_' || new_status, 'Delivery company ' || new_status,
    coalesce(nt, 'Your delivery company "' || c.name || '" is now ' || new_status || '.'), '/delivery-company', 'delivery_company_' || new_status || ':' || c.id || ':' || extract(epoch from now())::bigint);
end;
$$;

create function public.delivery_company_list(p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_admin() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'phone', c.phone, 'email', c.email, 'status', c.status,
            'status_note', c.status_note, 'created_at', c.created_at) order by c.created_at desc)
    from (select * from public.delivery_companies where p_status is null or status = p_status order by created_at desc limit 200) c), '[]');
end;
$$;

-- A manager sees only their own companies.
create function public.delivery_company_mine() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when not public.feature_on('delivery.department.enabled') then '[]'::jsonb else coalesce((
    select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'phone', c.phone, 'email', c.email, 'status', c.status,
             'status_note', c.status_note, 'created_at', c.created_at) order by c.created_at desc)
      from public.delivery_companies c
      join public.delivery_company_members m on m.company_id = c.id and m.user_id = (select auth.uid())), '[]') end
$$;

create function public.delivery_audit_list(p_company uuid default null, p_limit integer default 100) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.is_delivery_admin() or (p_company is not null and public.is_delivery_manager(p_company))) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', a.created_at, 'action', a.action, 'target_type', a.target_type,
            'target_id', a.target_id, 'actor_id', a.actor_id, 'metadata', a.metadata) order by a.id desc)
    from (select * from public.delivery_audit
           where (p_company is null or company_id = p_company)
             and (public.is_delivery_admin() or company_id = p_company)
           order by id desc limit least(greatest(coalesce(p_limit, 100), 1), 300)) a), '[]');
end;
$$;

revoke execute on function public.delivery_audit_frozen(), public.is_delivery_admin(), public.is_delivery_manager(uuid),
  public.delivery_audit_add(uuid, text, text, text, jsonb), public.delivery_admin_grant(uuid, text), public.delivery_admin_revoke(uuid, text),
  public.delivery_company_apply(text, text, text), public.delivery_company_review(uuid, text, text), public.delivery_company_list(text),
  public.delivery_company_mine(), public.delivery_audit_list(uuid, integer) from public, anon, authenticated;
grant execute on function public.delivery_admin_grant(uuid, text), public.delivery_admin_revoke(uuid, text),
  public.delivery_company_apply(text, text, text), public.delivery_company_review(uuid, text, text), public.delivery_company_list(text),
  public.delivery_company_mine(), public.delivery_audit_list(uuid, integer) to authenticated;
