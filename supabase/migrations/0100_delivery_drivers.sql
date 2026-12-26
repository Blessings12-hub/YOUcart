-- 0100: delivery department, milestone 2: drivers. OFF unless delivery.department.enabled is on (see 0099).
--
-- A driver has an ordinary account and applies to ONE delivery company. The application stays "pending" until that company's manager
-- approves it. Managers can suspend and reactivate; a delivery administrator may suspend (safety) but not approve.
-- Sensitive details (identity, licence, plate, emergency contact, document files) sit in a closed table and a private bucket.
-- They are read only through delivery_driver_private_view(), which writes an audit line each time.
-- Rollback plan: leave the switch off. Tables are used by nothing else yet.

create table public.delivery_company_areas (
  company_id uuid not null references public.delivery_companies (id) on delete cascade,
  location_id integer not null references public.locations (id) on delete cascade,
  primary key (company_id, location_id)
);
create index delivery_company_areas_location_idx on public.delivery_company_areas (location_id);
alter table public.delivery_company_areas enable row level security;

create table public.delivery_company_vehicles (
  company_id uuid not null references public.delivery_companies (id) on delete cascade,
  vehicle_type text not null check (vehicle_type in ('bicycle', 'motorbike', 'car', 'van', 'truck')),
  primary key (company_id, vehicle_type)
);
alter table public.delivery_company_vehicles enable row level security;

create table public.delivery_company_drivers (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.delivery_companies (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  full_name text not null check (char_length(full_name) between 2 and 80),
  phone text not null check (char_length(phone) between 7 and 20),
  email text check (email is null or char_length(email) <= 120),
  vehicle_type text not null check (vehicle_type in ('bicycle', 'motorbike', 'car', 'van', 'truck')),
  photo_path text,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'suspended')),
  status_note text check (status_note is null or char_length(status_note) <= 300),
  availability text not null default 'offline' check (availability in ('offline', 'available', 'busy')),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (status = 'approved' or availability = 'offline')
);
-- One live application or job per person: a person cannot be pending or active in two companies at once.
create unique index delivery_driver_one_live on public.delivery_company_drivers (user_id) where status in ('pending', 'approved', 'suspended');
create index delivery_driver_company_idx on public.delivery_company_drivers (company_id, status);
create index delivery_driver_reviewer_idx on public.delivery_company_drivers (reviewed_by);
alter table public.delivery_company_drivers enable row level security;

create table public.delivery_driver_areas (
  driver_id uuid not null references public.delivery_company_drivers (id) on delete cascade,
  location_id integer not null references public.locations (id) on delete cascade,
  primary key (driver_id, location_id)
);
create index delivery_driver_areas_location_idx on public.delivery_driver_areas (location_id);
alter table public.delivery_driver_areas enable row level security;

create table public.delivery_driver_private (
  driver_id uuid primary key references public.delivery_company_drivers (id) on delete cascade,
  identity_type text not null check (identity_type in ('nrc', 'passport')),
  identity_number text not null check (char_length(identity_number) between 4 and 40),
  licence_number text check (licence_number is null or char_length(licence_number) between 3 and 40),
  licence_expiry date,
  vehicle_registration text check (vehicle_registration is null or char_length(vehicle_registration) between 3 and 20),
  emergency_name text not null check (char_length(emergency_name) between 2 and 80),
  emergency_phone text not null check (char_length(emergency_phone) between 7 and 20),
  id_front_path text,
  id_back_path text,
  licence_path text
);
alter table public.delivery_driver_private enable row level security;

-- ---------------------------------------------------------------------------
-- Private bucket for driver documents (folder = the driver's own user id)
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('delivery-documents', 'delivery-documents', false, 8388608, array['image/jpeg', 'image/png', 'application/pdf'])
on conflict (id) do nothing;

-- The company's manager (or the delivery administrator) may read the files of a driver of that company. Policies need a function the
-- signed-in role may run, so this one answers only true or false and takes the folder owner's id.
create function public.delivery_can_read_driver_files(p_owner uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select public.is_delivery_admin()
      or exists (select 1 from public.delivery_company_drivers d
                  where d.user_id = p_owner and public.is_delivery_manager(d.company_id))
$$;
revoke execute on function public.delivery_can_read_driver_files(uuid) from public, anon;
grant execute on function public.delivery_can_read_driver_files(uuid) to authenticated;

create policy "delivery documents: upload to own folder" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'delivery-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "delivery documents: read own files" on storage.objects
  for select to authenticated
  using (bucket_id = 'delivery-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "delivery documents: manager or delivery admin can read" on storage.objects
  for select to authenticated
  using (bucket_id = 'delivery-documents'
         and public.delivery_can_read_driver_files(case when (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
                                                        then ((storage.foldername(name))[1])::uuid end));

-- ---------------------------------------------------------------------------
-- Company set-up: areas and vehicle categories (manager only)
-- ---------------------------------------------------------------------------

create function public.delivery_company_set_areas(p_company uuid, p_locations integer[]) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if coalesce(array_length(p_locations, 1), 0) > 100 then
    raise exception 'Too many areas.' using errcode = 'check_violation';
  end if;
  delete from public.delivery_company_areas where company_id = p_company;
  insert into public.delivery_company_areas (company_id, location_id)
    select p_company, l.id from public.locations l where l.id = any (coalesce(p_locations, '{}'));
  perform public.delivery_audit_add(p_company, 'company.areas', 'company', p_company::text, jsonb_build_object('count', coalesce(array_length(p_locations, 1), 0)));
end;
$$;

create function public.delivery_company_set_vehicles(p_company uuid, p_types text[]) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if exists (select 1 from unnest(coalesce(p_types, '{}')) t where t not in ('bicycle', 'motorbike', 'car', 'van', 'truck')) then
    raise exception 'Unknown vehicle type.' using errcode = 'check_violation';
  end if;
  delete from public.delivery_company_vehicles where company_id = p_company;
  insert into public.delivery_company_vehicles (company_id, vehicle_type) select p_company, t from (select distinct unnest(coalesce(p_types, '{}')) t) x;
  perform public.delivery_audit_add(p_company, 'company.vehicles', 'company', p_company::text, jsonb_build_object('types', p_types));
end;
$$;

-- ---------------------------------------------------------------------------
-- Driver registration
-- ---------------------------------------------------------------------------

create function public.delivery_driver_register(
  p_company uuid, p_full_name text, p_phone text, p_email text, p_vehicle_type text, p_vehicle_registration text,
  p_identity_type text, p_identity_number text, p_licence_number text, p_licence_expiry date,
  p_emergency_name text, p_emergency_phone text, p_photo_path text, p_id_front_path text, p_id_back_path text, p_licence_path text,
  p_locations integer[]
) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  new_id uuid;
  nm text := nullif(btrim(coalesce(p_full_name, '')), '');
  paths text[] := array[p_photo_path, p_id_front_path, p_id_back_path, p_licence_path];
  pth text;
  mgr record;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.feature_on('delivery.department.enabled') then
    raise exception 'Delivery driver sign-up is not open yet.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.delivery_companies c where c.id = p_company and c.status = 'approved') then
    raise exception 'Choose an approved delivery company.' using errcode = 'check_violation';
  end if;
  if nm is null or char_length(nm) not between 2 and 80 then
    raise exception 'Enter your full name.' using errcode = 'check_violation';
  end if;
  if p_vehicle_type is null or p_vehicle_type not in ('bicycle', 'motorbike', 'car', 'van', 'truck') then
    raise exception 'Choose your vehicle type.' using errcode = 'check_violation';
  end if;
  if p_identity_type is null or p_identity_type not in ('nrc', 'passport') or char_length(btrim(coalesce(p_identity_number, ''))) not between 4 and 40 then
    raise exception 'Enter your NRC or passport number.' using errcode = 'check_violation';
  end if;
  if p_vehicle_type in ('motorbike', 'car', 'van', 'truck') then
    if p_licence_number is null or p_licence_expiry is null or p_vehicle_registration is null then
      raise exception 'Motor vehicles need a driver''s licence number and expiry, and the number plate.' using errcode = 'check_violation';
    end if;
    if p_licence_expiry < current_date then
      raise exception 'That driver''s licence has expired.' using errcode = 'check_violation';
    end if;
  end if;
  if nullif(btrim(coalesce(p_emergency_name, '')), '') is null or char_length(btrim(coalesce(p_emergency_phone, ''))) not between 7 and 20 then
    raise exception 'Add an emergency contact (name and phone).' using errcode = 'check_violation';
  end if;
  if p_photo_path is null or p_id_front_path is null then
    raise exception 'A profile photo and the front of your ID are required.' using errcode = 'check_violation';
  end if;
  foreach pth in array paths loop
    if pth is not null and (pth not like uid::text || '/%' or char_length(pth) > 200) then
      raise exception 'Upload your documents to your own folder.' using errcode = 'check_violation';
    end if;
  end loop;
  if coalesce(array_length(p_locations, 1), 0) = 0 then
    raise exception 'Choose at least one area where you will work.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_driver_register', 3, 1440);
  if exists (select 1 from public.delivery_company_drivers where user_id = uid and status in ('pending', 'approved', 'suspended')) then
    raise exception 'You already have a driver application or account.' using errcode = 'unique_violation';
  end if;

  insert into public.delivery_company_drivers (company_id, user_id, full_name, phone, email, vehicle_type, photo_path)
  values (p_company, uid, nm, btrim(coalesce(p_phone, '')), nullif(btrim(coalesce(p_email, '')), ''), p_vehicle_type, p_photo_path)
  returning id into new_id;
  insert into public.delivery_driver_private (driver_id, identity_type, identity_number, licence_number, licence_expiry, vehicle_registration,
                                              emergency_name, emergency_phone, id_front_path, id_back_path, licence_path)
  values (new_id, p_identity_type, btrim(p_identity_number), nullif(btrim(coalesce(p_licence_number, '')), ''), p_licence_expiry,
          nullif(btrim(coalesce(p_vehicle_registration, '')), ''), btrim(p_emergency_name), btrim(p_emergency_phone),
          p_id_front_path, p_id_back_path, p_licence_path);
  insert into public.delivery_driver_areas (driver_id, location_id)
    select new_id, l.id from public.locations l where l.id = any (p_locations);
  perform public.delivery_audit_add(p_company, 'driver.apply', 'driver', new_id::text, jsonb_build_object('vehicle', p_vehicle_type));
  for mgr in select user_id from public.delivery_company_members where company_id = p_company and role = 'manager' loop
    perform public.notify(mgr.user_id, 'account', 'delivery_driver_applied', 'New driver application',
      nm || ' applied to drive for your company.', '/delivery-company', 'delivery_driver_applied:' || new_id);
  end loop;
  return new_id;
end;
$$;

-- Approve / reject / suspend / reactivate. Managers decide; a delivery administrator may only suspend.
create function public.delivery_driver_review(p_driver uuid, p_decision text, p_note text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  d public.delivery_company_drivers;
  nt text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
  new_status text;
  by_manager boolean;
begin
  select * into d from public.delivery_company_drivers where id = p_driver for update;
  if not found then
    raise exception 'No such driver.' using errcode = 'no_data_found';
  end if;
  by_manager := public.is_delivery_manager(d.company_id);
  if not (by_manager or (p_decision = 'suspend' and public.is_delivery_admin())) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if d.user_id = (select auth.uid()) then
    raise exception 'You cannot review your own application.' using errcode = 'insufficient_privilege';
  end if;
  new_status := case p_decision when 'approve' then 'approved' when 'reject' then 'rejected' when 'suspend' then 'suspended'
                                when 'reactivate' then 'approved' else null end;
  if new_status is null then
    raise exception 'Choose approve, reject, suspend or reactivate.' using errcode = 'check_violation';
  end if;
  if p_decision in ('reject', 'suspend') and nt is null then
    raise exception 'Say why.' using errcode = 'check_violation';
  end if;
  if (p_decision in ('approve', 'reject') and d.status <> 'pending') or (p_decision = 'suspend' and d.status <> 'approved')
     or (p_decision = 'reactivate' and d.status <> 'suspended') then
    raise exception 'That is not possible while the driver is "%".', d.status using errcode = 'check_violation';
  end if;
  update public.delivery_company_drivers
     set status = new_status, status_note = nt, reviewed_by = (select auth.uid()), reviewed_at = now(),
         availability = 'offline'
   where id = d.id;
  perform public.delivery_audit_add(d.company_id, 'driver.' || p_decision, 'driver', d.id::text, jsonb_build_object('note', nt));
  perform public.notify(d.user_id, 'account', 'delivery_driver_' || new_status, 'Driver account ' || new_status,
    coalesce(nt, 'Your delivery driver account is now ' || new_status || '.'), '/delivery-driver',
    'delivery_driver_' || new_status || ':' || d.id || ':' || extract(epoch from now())::bigint);
end;
$$;

create function public.delivery_driver_list(p_company uuid, p_status text default null) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_delivery_manager(p_company) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'full_name', d.full_name, 'phone', d.phone, 'vehicle_type', d.vehicle_type,
            'status', d.status, 'availability', d.availability, 'status_note', d.status_note, 'created_at', d.created_at) order by d.created_at desc)
    from (select * from public.delivery_company_drivers where company_id = p_company and (p_status is null or status = p_status)
           order by created_at desc limit 300) d), '[]');
end;
$$;

-- Identity, licence, plate, emergency contact and document file paths. Manager of that company or the delivery administrator. Always audited.
create function public.delivery_driver_private_view(p_driver uuid) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.delivery_company_drivers;
  p public.delivery_driver_private;
begin
  select * into d from public.delivery_company_drivers where id = p_driver;
  if not found or not (public.is_delivery_manager(d.company_id) or public.is_delivery_admin()) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  select * into p from public.delivery_driver_private where driver_id = d.id;
  perform public.delivery_audit_add(d.company_id, 'driver.private_viewed', 'driver', d.id::text, '{}');
  return jsonb_build_object('driver_id', d.id, 'full_name', d.full_name, 'photo_path', d.photo_path, 'identity_type', p.identity_type,
    'identity_number', p.identity_number, 'licence_number', p.licence_number, 'licence_expiry', p.licence_expiry,
    'vehicle_registration', p.vehicle_registration, 'emergency_name', p.emergency_name, 'emergency_phone', p.emergency_phone,
    'id_front_path', p.id_front_path, 'id_back_path', p.id_back_path, 'licence_path', p.licence_path);
end;
$$;

-- The driver's own record: no identity numbers, only what they need to see.
create function public.delivery_driver_mine() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select case when not public.feature_on('delivery.department.enabled') then null else (
    select jsonb_build_object('id', d.id, 'company_id', d.company_id, 'company_name', c.name, 'full_name', d.full_name,
             'vehicle_type', d.vehicle_type, 'status', d.status, 'availability', d.availability, 'status_note', d.status_note)
      from public.delivery_company_drivers d join public.delivery_companies c on c.id = d.company_id
     where d.user_id = (select auth.uid()) and d.status in ('pending', 'approved', 'suspended')
     limit 1) end
$$;

create function public.delivery_driver_set_availability(p_availability text) returns void
language plpgsql security definer set search_path = ''
as $$
declare uid uuid := (select auth.uid());
begin
  if p_availability not in ('offline', 'available') then
    raise exception 'Choose offline or available.' using errcode = 'check_violation';
  end if;
  if not public.feature_on('delivery.department.enabled') then
    raise exception 'Delivery is not open yet.' using errcode = 'check_violation';
  end if;
  update public.delivery_company_drivers set availability = p_availability
   where user_id = uid and status = 'approved' and availability <> 'busy';
  if not found then
    raise exception 'Only an approved driver who is not on a delivery can change this.' using errcode = 'check_violation';
  end if;
end;
$$;

revoke execute on function public.delivery_company_set_areas(uuid, integer[]), public.delivery_company_set_vehicles(uuid, text[]),
  public.delivery_driver_register(uuid, text, text, text, text, text, text, text, text, date, text, text, text, text, text, text, integer[]),
  public.delivery_driver_review(uuid, text, text), public.delivery_driver_list(uuid, text), public.delivery_driver_private_view(uuid),
  public.delivery_driver_mine(), public.delivery_driver_set_availability(text) from public, anon, authenticated;
grant execute on function public.delivery_company_set_areas(uuid, integer[]), public.delivery_company_set_vehicles(uuid, text[]),
  public.delivery_driver_register(uuid, text, text, text, text, text, text, text, text, date, text, text, text, text, text, text, integer[]),
  public.delivery_driver_review(uuid, text, text), public.delivery_driver_list(uuid, text), public.delivery_driver_private_view(uuid),
  public.delivery_driver_mine(), public.delivery_driver_set_availability(text) to authenticated;
