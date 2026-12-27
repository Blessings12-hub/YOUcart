-- 0105: delivery department, access by appointment only.
-- Before: anyone could apply as a delivery company and any signed-in person could sign up as a driver.
-- Now:
--   * YOUcart's delivery administrator (two-step sign-in) creates a company and names its manager.
--   * Company managers also need two-step sign-in for every manager action.
--   * A manager invites a person to drive for the company; only an invited person can send driver details, and the manager still approves.
--   * One call tells the app which delivery screens a person may see (it never decides anything: the database still checks every action).
-- OFF with the department switch. Rollback plan: leave the switch off.

-- ---------------------------------------------------------------------------
-- Managers need two-step sign-in
-- ---------------------------------------------------------------------------

create or replace function public.is_delivery_manager(p_company uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select public.feature_on('delivery.department.enabled')
     and coalesce((select auth.jwt() ->> 'aal'), '') = 'aal2'
     and exists (select 1 from public.delivery_company_members m
                  join public.delivery_companies c on c.id = m.company_id
                 where m.company_id = p_company and m.user_id = (select auth.uid()) and m.role = 'manager' and c.status = 'approved')
$$;

-- ---------------------------------------------------------------------------
-- Companies are created by the delivery administrator, not by applying
-- ---------------------------------------------------------------------------

revoke execute on function public.delivery_company_apply(text, text, text) from public, anon, authenticated;
drop function public.delivery_company_apply(text, text, text);

create function public.delivery_company_create(p_name text, p_phone text, p_email text, p_manager uuid, p_reason text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  nm text := nullif(btrim(coalesce(p_name, '')), '');
  ph text := nullif(btrim(coalesce(p_phone, '')), '');
  em text := nullif(btrim(coalesce(p_email, '')), '');
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  new_id uuid;
begin
  if not public.is_delivery_admin() then
    raise exception 'Only the delivery administrator can do this.' using errcode = 'insufficient_privilege';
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
  if why is null or char_length(why) < 5 then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  if p_manager is null or not exists (select 1 from public.profiles where id = p_manager) then
    raise exception 'Choose the person who will manage the company.' using errcode = 'no_data_found';
  end if;
  if exists (select 1 from public.delivery_companies where lower(name) = lower(nm)) then
    raise exception 'A company with that name already exists.' using errcode = 'unique_violation';
  end if;
  insert into public.delivery_companies (name, phone, email, status, created_by, reviewed_by, reviewed_at)
  values (nm, ph, em, 'approved', uid, uid, now()) returning id into new_id;
  insert into public.delivery_company_members (company_id, user_id, role) values (new_id, p_manager, 'manager');
  perform public.delivery_audit_add(new_id, 'company.create', 'company', new_id::text, jsonb_build_object('name', nm, 'manager', p_manager, 'reason', why));
  perform public.notify(p_manager, 'account', 'delivery_manager_appointed', 'You manage a delivery company',
    'YOUcart appointed you manager of ' || nm || '. Turn on two-step sign-in to use it.', '/delivery-company', 'delivery_manager_appointed:' || new_id);
  return new_id;
end;
$$;

create function public.delivery_company_manager_add(p_company uuid, p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300); c public.delivery_companies;
begin
  if not public.is_delivery_admin() then
    raise exception 'Only the delivery administrator can do this.' using errcode = 'insufficient_privilege';
  end if;
  if why is null or char_length(why) < 5 then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  select * into c from public.delivery_companies where id = p_company;
  if not found then raise exception 'No such company.' using errcode = 'no_data_found'; end if;
  if not exists (select 1 from public.profiles where id = p_user) then raise exception 'No such person.' using errcode = 'no_data_found'; end if;
  insert into public.delivery_company_members (company_id, user_id, role) values (p_company, p_user, 'manager') on conflict do nothing;
  perform public.delivery_audit_add(p_company, 'manager.add', 'user', p_user::text, jsonb_build_object('reason', why));
  perform public.notify(p_user, 'account', 'delivery_manager_appointed', 'You manage a delivery company',
    'YOUcart appointed you manager of ' || c.name || '. Turn on two-step sign-in to use it.', '/delivery-company', 'delivery_manager_appointed:' || p_company || ':' || p_user);
end;
$$;

create function public.delivery_company_manager_remove(p_company uuid, p_user uuid, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.is_delivery_admin() then
    raise exception 'Only the delivery administrator can do this.' using errcode = 'insufficient_privilege';
  end if;
  if why is null or char_length(why) < 5 then raise exception 'Say why.' using errcode = 'check_violation'; end if;
  if (select count(*) from public.delivery_company_members where company_id = p_company) <= 1 then
    raise exception 'A company needs at least one manager. Add the new manager first.' using errcode = 'check_violation';
  end if;
  delete from public.delivery_company_members where company_id = p_company and user_id = p_user;
  perform public.delivery_audit_add(p_company, 'manager.remove', 'user', p_user::text, jsonb_build_object('reason', why));
end;
$$;

-- ---------------------------------------------------------------------------
-- Drivers: invited by a manager, then they give their details
-- ---------------------------------------------------------------------------

create table public.delivery_driver_invites (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.delivery_companies (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  invited_by uuid references public.profiles (id) on delete set null,
  status text not null default 'open' check (status in ('open', 'used', 'cancelled')),
  created_at timestamptz not null default now(),
  closed_at timestamptz,
  check ((status = 'open') = (closed_at is null))
);
create unique index delivery_driver_invite_open on public.delivery_driver_invites (company_id, user_id) where status = 'open';
create index delivery_driver_invite_user_idx on public.delivery_driver_invites (user_id, status);
create index delivery_driver_invite_by_idx on public.delivery_driver_invites (invited_by);
alter table public.delivery_driver_invites enable row level security;

-- Driver details can only be saved by a person with an open invitation from that company. This guards the table itself,
-- so no other function can add a driver around it.
create function public.delivery_driver_require_invite() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare inv uuid;
begin
  select id into inv from public.delivery_driver_invites
   where company_id = new.company_id and user_id = new.user_id and status = 'open' for update;
  if inv is null then
    raise exception 'You need an invitation from a delivery company before you can sign up as a driver.' using errcode = 'insufficient_privilege';
  end if;
  update public.delivery_driver_invites set status = 'used', closed_at = now() where id = inv;
  return new;
end;
$$;
create trigger delivery_drivers_need_invite before insert on public.delivery_company_drivers
  for each row execute function public.delivery_driver_require_invite();

create function public.delivery_driver_invite(p_company uuid, p_user uuid) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare iid uuid; c public.delivery_companies;
begin
  if not public.is_delivery_manager(p_company) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into c from public.delivery_companies where id = p_company;
  if p_user is null or not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'Choose a person.' using errcode = 'no_data_found';
  end if;
  if p_user = (select auth.uid()) then raise exception 'You cannot invite yourself.' using errcode = 'check_violation'; end if;
  if exists (select 1 from public.delivery_company_drivers where user_id = p_user and status in ('pending', 'approved', 'suspended')) then
    raise exception 'That person already has a driver account.' using errcode = 'unique_violation';
  end if;
  perform public.enforce_rate_limit('delivery_driver_invite', 30, 1440);
  insert into public.delivery_driver_invites (company_id, user_id, invited_by) values (p_company, p_user, (select auth.uid()))
  on conflict (company_id, user_id) where status = 'open' do nothing returning id into iid;
  if iid is null then raise exception 'That person already has an open invitation.' using errcode = 'unique_violation'; end if;
  perform public.delivery_audit_add(p_company, 'driver.invite', 'user', p_user::text, '{}');
  perform public.notify(p_user, 'account', 'delivery_driver_invited', 'Invitation to drive for ' || c.name,
    'Open Delivery work and give your details to start.', '/driver', 'delivery_driver_invited:' || iid);
  return iid;
end;
$$;

create function public.delivery_driver_invite_cancel(p_invite uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare i public.delivery_driver_invites;
begin
  select * into i from public.delivery_driver_invites where id = p_invite for update;
  if not found or not public.is_delivery_manager(i.company_id) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if i.status <> 'open' then raise exception 'That invitation is already closed.' using errcode = 'check_violation'; end if;
  update public.delivery_driver_invites set status = 'cancelled', closed_at = now() where id = i.id;
  perform public.delivery_audit_add(i.company_id, 'driver.invite_cancel', 'user', i.user_id::text, '{}');
end;
$$;

create function public.delivery_driver_invite_list(p_company uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'user_id', i.user_id, 'name', p.display_name, 'status', i.status, 'created_at', i.created_at)
      order by i.created_at desc)
    from (select * from public.delivery_driver_invites where company_id = p_company order by created_at desc limit 100) i
    join public.profiles p on p.id = i.user_id), '[]');
end;
$$;

create function public.delivery_driver_invites_mine() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when not public.feature_on('delivery.department.enabled') then '[]'::jsonb else coalesce((
    select jsonb_agg(jsonb_build_object('id', i.id, 'company_id', c.id, 'company_name', c.name, 'created_at', i.created_at) order by i.created_at desc)
      from public.delivery_driver_invites i join public.delivery_companies c on c.id = i.company_id and c.status = 'approved'
     where i.user_id = (select auth.uid()) and i.status = 'open'), '[]') end
$$;

-- ---------------------------------------------------------------------------
-- Which delivery screens may this person see?  (menu only; every action is still checked by the database)
-- ---------------------------------------------------------------------------

create function public.delivery_my_access() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when (select auth.uid()) is null or not public.feature_on('delivery.department.enabled') then
    jsonb_build_object('admin', false, 'companies', '[]'::jsonb, 'driver', null, 'invites', 0)
  else jsonb_build_object(
    'admin', exists (select 1 from public.delivery_admins a where a.user_id = (select auth.uid())),
    'companies', coalesce((select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.name)
                             from public.delivery_company_members m join public.delivery_companies c on c.id = m.company_id and c.status = 'approved'
                            where m.user_id = (select auth.uid())), '[]'),
    'driver', (select d.status from public.delivery_company_drivers d where d.user_id = (select auth.uid()) and d.status in ('pending', 'approved', 'suspended') limit 1),
    'invites', (select count(*) from public.delivery_driver_invites i join public.delivery_companies c on c.id = i.company_id and c.status = 'approved'
                 where i.user_id = (select auth.uid()) and i.status = 'open')) end
$$;

-- Technical admins can see who the delivery administrators are.
create function public.delivery_admin_list() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('tech_admin') then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', a.user_id, 'name', p.display_name, 'since', a.created_at) order by a.created_at)
                     from public.delivery_admins a join public.profiles p on p.id = a.user_id), '[]');
end;
$$;

revoke execute on function public.delivery_driver_require_invite(), public.delivery_company_create(text, text, text, uuid, text),
  public.delivery_company_manager_add(uuid, uuid, text), public.delivery_company_manager_remove(uuid, uuid, text),
  public.delivery_driver_invite(uuid, uuid), public.delivery_driver_invite_cancel(uuid), public.delivery_driver_invite_list(uuid),
  public.delivery_driver_invites_mine(), public.delivery_my_access(), public.delivery_admin_list() from public, anon, authenticated;
grant execute on function public.delivery_company_create(text, text, text, uuid, text),
  public.delivery_company_manager_add(uuid, uuid, text), public.delivery_company_manager_remove(uuid, uuid, text),
  public.delivery_driver_invite(uuid, uuid), public.delivery_driver_invite_cancel(uuid), public.delivery_driver_invite_list(uuid),
  public.delivery_driver_invites_mine(), public.delivery_my_access(), public.delivery_admin_list() to authenticated;
