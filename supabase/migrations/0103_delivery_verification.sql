-- 0103: delivery department, milestone 5: secure collection and delivery checks, proof photos, failed-attempt log.
-- OFF with the department switch. Rollback plan: leave the switch off.
--
-- Rules the server enforces (the driver's phone cannot skip any of them):
--   * Collection needs the seller's code: a 6-digit PIN or a QR token. Delivery needs the buyer's code. Codes are made from a secure
--     random source, valid for a short time, usable ONCE, and stored only as salted hashes (nobody can read a PIN back from the database).
--   * A new code replaces the old one. Five wrong tries lock the code and tell the seller or buyer and the company manager.
--   * Every wrong try is written to a log with who, when and why.
--   * A delivery cannot be completed without at least one delivery photo, and a photo is always tied to the job and to the driver on it.
--   * GPS on a photo is ignored unless the owner turns on delivery.proof.gps_allowed (privacy: off by default).
-- Only these functions can move a job to collected, in transit or delivered; there is no direct write to the table.

insert into public.platform_settings (key, value, note) values
  ('delivery.code.valid_minutes', '30', 'How long a collection or delivery code stays valid after it is shown.'),
  ('delivery.code.max_wrong_tries', '5', 'Wrong tries before a code is locked.'),
  ('delivery.proof.gps_allowed', '0', 'Keep GPS coordinates sent with proof photos (1) or throw them away (0). Needs the privacy notice updated first.')
on conflict (key) do nothing;

create table public.delivery_codes (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.delivery_jobs (id) on delete cascade,
  purpose text not null check (purpose in ('collection', 'delivery')),
  salt text not null,
  pin_hash text not null,
  qr_hash text not null,
  expires_at timestamptz not null,
  used_at timestamptz,
  superseded_at timestamptz,
  wrong_tries integer not null default 0,
  locked_at timestamptz,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now()
);
create index delivery_codes_job_idx on public.delivery_codes (job_id, purpose, created_at desc);
create index delivery_codes_creator_idx on public.delivery_codes (created_by);
alter table public.delivery_codes enable row level security;

create table public.delivery_verify_log (
  id bigint generated always as identity primary key,
  job_id uuid not null references public.delivery_jobs (id) on delete cascade,
  purpose text not null,
  actor_id uuid references public.profiles (id) on delete set null,
  ok boolean not null,
  reason text,
  created_at timestamptz not null default now()
);
create index delivery_verify_log_job_idx on public.delivery_verify_log (job_id, id);
create index delivery_verify_log_actor_idx on public.delivery_verify_log (actor_id);
alter table public.delivery_verify_log enable row level security;
create trigger delivery_verify_log_frozen before update or delete on public.delivery_verify_log
  for each row execute function public.immutable_row();

create table public.delivery_proofs (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.delivery_jobs (id) on delete cascade,
  driver_id uuid not null references public.delivery_company_drivers (id) on delete restrict,
  kind text not null check (kind in ('pickup', 'delivery', 'damage', 'failure')),
  storage_path text not null check (char_length(storage_path) <= 200),
  latitude numeric(9, 6) check (latitude between -90 and 90),
  longitude numeric(9, 6) check (longitude between -180 and 180),
  taken_at timestamptz not null default now(),
  unique (storage_path)
);
create index delivery_proofs_job_idx on public.delivery_proofs (job_id, kind);
create index delivery_proofs_driver_idx on public.delivery_proofs (driver_id);
alter table public.delivery_proofs enable row level security;
create trigger delivery_proofs_frozen before update or delete on public.delivery_proofs
  for each row execute function public.immutable_row();

-- ---------------------------------------------------------------------------
-- Making and checking codes
-- ---------------------------------------------------------------------------

create function public.delivery_hash(p_salt text, p_value text) returns text
language sql immutable set search_path = ''
as $$ select encode(sha256(convert_to(p_salt || ':' || btrim(coalesce(p_value, '')), 'UTF8')), 'hex') $$;

-- Secure random: the database's random uuid comes from the operating system's secure generator (not random()).
create function public.delivery_random_pin() returns text
language sql volatile set search_path = ''
as $$ select lpad((('x' || substr(replace(gen_random_uuid()::text, '-', ''), 1, 12))::bit(48)::bigint % 1000000)::text, 6, '0') $$;

create function public.delivery_code_issue(p_job uuid, p_purpose text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid()); j public.delivery_jobs; o public.orders; salt text := replace(gen_random_uuid()::text, '-', '');
  pin text := public.delivery_random_pin(); qr text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
  mins integer := public.setting_numeric('delivery.code.valid_minutes', 30)::integer; exp timestamptz;
begin
  select * into j from public.delivery_jobs where id = p_job for update;
  if not found then raise exception 'No such delivery.' using errcode = 'no_data_found'; end if;
  select * into o from public.orders where id = j.order_id;
  if p_purpose = 'collection' then
    if not public.order_is_seller_side(o) then raise exception 'Only the seller can show the collection code.' using errcode = 'insufficient_privilege'; end if;
    if j.status <> 'accepted' then raise exception 'The code can be shown once a driver has accepted and before collection.' using errcode = 'check_violation'; end if;
  elsif p_purpose = 'delivery' then
    if o.buyer_id <> uid then raise exception 'Only the buyer can show the delivery code.' using errcode = 'insufficient_privilege'; end if;
    if j.status <> 'in_transit' then raise exception 'The code can be shown once the driver is on the way to you.' using errcode = 'check_violation'; end if;
  else
    raise exception 'Unknown code type.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_code_issue', 20, 60);
  update public.delivery_codes set superseded_at = now() where job_id = j.id and purpose = p_purpose and used_at is null and superseded_at is null;
  exp := now() + make_interval(mins => mins);
  insert into public.delivery_codes (job_id, purpose, salt, pin_hash, qr_hash, expires_at, created_by)
  values (j.id, p_purpose, salt, public.delivery_hash(salt, pin), public.delivery_hash(salt, qr), exp, uid);
  -- the plain code is returned once, here, and never stored
  return jsonb_build_object('pin', pin, 'qr', qr, 'expires_at', exp);
end;
$$;

-- Shared check for both steps. Returns a small answer; a wrong code is an answer (not an error) so the counter and the log are kept.
create function public.delivery_code_check(p_job uuid, p_purpose text, p_pin text, p_qr text) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid()); c public.delivery_codes; max_tries integer := public.setting_numeric('delivery.code.max_wrong_tries', 5)::integer;
  good boolean; mgr record; j public.delivery_jobs;
begin
  select * into j from public.delivery_jobs where id = p_job;
  select * into c from public.delivery_codes where job_id = p_job and purpose = p_purpose and superseded_at is null and used_at is null
    order by created_at desc limit 1 for update;
  if not found then
    insert into public.delivery_verify_log (job_id, purpose, actor_id, ok, reason) values (p_job, p_purpose, uid, false, 'no active code');
    return jsonb_build_object('ok', false, 'reason', 'Ask for a new code.');
  end if;
  if c.locked_at is not null then
    insert into public.delivery_verify_log (job_id, purpose, actor_id, ok, reason) values (p_job, p_purpose, uid, false, 'code locked');
    return jsonb_build_object('ok', false, 'reason', 'This code is locked. Ask for a new code.');
  end if;
  if c.expires_at < now() then
    insert into public.delivery_verify_log (job_id, purpose, actor_id, ok, reason) values (p_job, p_purpose, uid, false, 'code expired');
    return jsonb_build_object('ok', false, 'reason', 'This code has expired. Ask for a new code.');
  end if;
  good := (nullif(btrim(coalesce(p_pin, '')), '') is not null and public.delivery_hash(c.salt, p_pin) = c.pin_hash)
       or (nullif(btrim(coalesce(p_qr, '')), '') is not null and public.delivery_hash(c.salt, p_qr) = c.qr_hash);
  if not good then
    update public.delivery_codes set wrong_tries = wrong_tries + 1, locked_at = case when wrong_tries + 1 >= max_tries then now() end where id = c.id;
    insert into public.delivery_verify_log (job_id, purpose, actor_id, ok, reason) values (p_job, p_purpose, uid, false, 'wrong code');
    if c.wrong_tries + 1 >= max_tries then
      perform public.notify(case p_purpose when 'collection' then j.seller_id else j.buyer_id end, 'orders', 'delivery_code_locked', 'Delivery code locked',
        'Someone entered the wrong code too many times. Show a new code only to your driver.', '/orders', 'delivery_code_locked:' || c.id);
      for mgr in select user_id from public.delivery_company_members where company_id = j.company_id loop
        perform public.notify(mgr.user_id, 'account', 'delivery_code_locked', 'Driver locked a delivery code', 'Too many wrong codes were entered on a delivery.', '/delivery-company', 'delivery_code_locked_m:' || c.id || ':' || mgr.user_id);
      end loop;
    end if;
    return jsonb_build_object('ok', false, 'reason', 'That code is not right.', 'tries_left', greatest(max_tries - c.wrong_tries - 1, 0));
  end if;
  update public.delivery_codes set used_at = now() where id = c.id;
  insert into public.delivery_verify_log (job_id, purpose, actor_id, ok, reason) values (p_job, p_purpose, uid, true, null);
  return jsonb_build_object('ok', true);
end;
$$;

-- The assigned driver, and only that driver, may verify.
create function public.delivery_assigned_driver(p_job uuid) returns public.delivery_company_drivers
language sql stable security definer set search_path = ''
as $$
  select d.* from public.delivery_company_drivers d join public.delivery_jobs j on j.driver_id = d.id
   where j.id = p_job and d.user_id = (select auth.uid()) and d.status = 'approved'
$$;

create function public.delivery_collect_verify(p_job uuid, p_pin text default null, p_qr text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; d public.delivery_company_drivers; res jsonb;
begin
  d := public.delivery_assigned_driver(p_job);
  if d.id is null then raise exception 'This delivery is not assigned to you.' using errcode = 'insufficient_privilege'; end if;
  select * into j from public.delivery_jobs where id = p_job for update;
  if j.status <> 'accepted' then raise exception 'You can only collect a job you have accepted.' using errcode = 'check_violation'; end if;
  perform public.enforce_rate_limit('delivery_verify', 40, 60);
  res := public.delivery_code_check(p_job, 'collection', p_pin, p_qr);
  if (res ->> 'ok')::boolean then
    perform public.delivery_job_move(j.id, 'collected', 'driver', 'package collected (seller code verified)');
    perform public.notify(j.buyer_id, 'orders', 'delivery_collected', 'Your package was collected', 'The driver has your package.', '/orders', 'delivery_collected:' || j.id);
  end if;
  return res;
end;
$$;

create function public.delivery_start_transit(p_job uuid) returns void
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; d public.delivery_company_drivers;
begin
  d := public.delivery_assigned_driver(p_job);
  if d.id is null then raise exception 'This delivery is not assigned to you.' using errcode = 'insufficient_privilege'; end if;
  select * into j from public.delivery_jobs where id = p_job for update;
  if j.status <> 'collected' then raise exception 'Collect the package first.' using errcode = 'check_violation'; end if;
  perform public.delivery_job_move(j.id, 'in_transit', 'driver', 'on the way to the buyer');
  perform public.notify(j.buyer_id, 'orders', 'delivery_on_the_way', 'Your delivery is on the way', 'Have your delivery code ready for the driver.', '/orders', 'delivery_transit:' || j.id);
end;
$$;

create function public.delivery_complete_verify(p_job uuid, p_pin text default null, p_qr text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare j public.delivery_jobs; d public.delivery_company_drivers; res jsonb;
begin
  d := public.delivery_assigned_driver(p_job);
  if d.id is null then raise exception 'This delivery is not assigned to you.' using errcode = 'insufficient_privilege'; end if;
  select * into j from public.delivery_jobs where id = p_job for update;
  if j.status <> 'in_transit' then raise exception 'The delivery is not in progress.' using errcode = 'check_violation'; end if;
  if not exists (select 1 from public.delivery_proofs where job_id = j.id and kind = 'delivery') then
    raise exception 'Take a photo of the delivered package first.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('delivery_verify', 40, 60);
  res := public.delivery_code_check(p_job, 'delivery', p_pin, p_qr);
  if (res ->> 'ok')::boolean then
    perform public.delivery_job_move(j.id, 'delivered', 'driver', 'delivered (buyer code verified)');
    update public.delivery_company_drivers set availability = 'available' where id = d.id;
    -- same effect as the seller marking the order handed over; the buyer still confirms receipt in the order as before
    update public.orders set handed_over_at = now(), expires_at = null, quantity_delivered = quantity
     where id = j.order_id and status = 'confirmed' and handed_over_at is null;
    perform public.order_add_event(j.order_id, 'system', 'handed_over', 'Delivered by the driver. The buyer''s code was entered.');
    perform public.notify(j.seller_id, 'orders', 'delivery_delivered', 'Delivered', 'The driver handed the order to the buyer.', '/orders', 'delivery_done_s:' || j.id);
    perform public.notify(j.buyer_id, 'orders', 'delivery_delivered', 'Delivered', 'Please confirm you received your order.', '/orders', 'delivery_done_b:' || j.id);
  end if;
  return res;
end;
$$;

-- ---------------------------------------------------------------------------
-- Proof photos
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('delivery-proofs', 'delivery-proofs', false, 8388608, array['image/jpeg', 'image/png'])
on conflict (id) do nothing;

create function public.delivery_proof_can_upload(p_job uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.delivery_jobs j join public.delivery_company_drivers d on d.id = j.driver_id
                  where j.id = p_job and d.user_id = (select auth.uid()) and d.status = 'approved'
                    and j.status in ('accepted', 'collected', 'in_transit'))
$$;
create function public.delivery_proof_can_read(p_job uuid) returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.delivery_jobs j
                  where j.id = p_job and (j.buyer_id = (select auth.uid()) or j.seller_id = (select auth.uid())
                        or (j.company_id is not null and public.is_delivery_manager(j.company_id))
                        or exists (select 1 from public.delivery_company_drivers d where d.id = j.driver_id and d.user_id = (select auth.uid()))))
      or public.is_delivery_admin()
$$;
revoke execute on function public.delivery_proof_can_upload(uuid), public.delivery_proof_can_read(uuid) from public, anon;
grant execute on function public.delivery_proof_can_upload(uuid), public.delivery_proof_can_read(uuid) to authenticated;

create policy "delivery proofs: assigned driver uploads" on storage.objects for insert to authenticated
  with check (bucket_id = 'delivery-proofs' and (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
              and public.delivery_proof_can_upload(((storage.foldername(name))[1])::uuid));
create policy "delivery proofs: parties can read" on storage.objects for select to authenticated
  using (bucket_id = 'delivery-proofs' and (storage.foldername(name))[1] ~ '^[0-9a-f-]{36}$'
         and public.delivery_proof_can_read(((storage.foldername(name))[1])::uuid));

create function public.delivery_proof_add(p_job uuid, p_kind text, p_path text, p_lat numeric default null, p_lng numeric default null) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare d public.delivery_company_drivers; pid uuid; gps boolean := public.setting_numeric('delivery.proof.gps_allowed', 0) = 1;
begin
  d := public.delivery_assigned_driver(p_job);
  if d.id is null then raise exception 'This delivery is not assigned to you.' using errcode = 'insufficient_privilege'; end if;
  if not exists (select 1 from public.delivery_jobs where id = p_job and status in ('accepted', 'collected', 'in_transit')) then
    raise exception 'Photos can only be added while the delivery is in progress.' using errcode = 'check_violation';
  end if;
  if p_kind not in ('pickup', 'delivery', 'damage', 'failure') then raise exception 'Unknown photo type.' using errcode = 'check_violation'; end if;
  if p_path is null or p_path not like p_job::text || '/%' then raise exception 'Upload the photo into this delivery''s folder.' using errcode = 'check_violation'; end if;
  perform public.enforce_rate_limit('delivery_proof', 60, 60);
  insert into public.delivery_proofs (job_id, driver_id, kind, storage_path, latitude, longitude)
  values (p_job, d.id, p_kind, p_path, case when gps then p_lat end, case when gps then p_lng end) returning id into pid;
  perform public.delivery_job_log(p_job, 'driver', 'photo added (' || p_kind || ')', null, null);
  return pid;
end;
$$;

create function public.delivery_proof_list(p_job uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.delivery_proof_can_read(p_job) then raise exception 'Not allowed.' using errcode = 'insufficient_privilege'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'kind', p.kind, 'path', p.storage_path, 'taken_at', p.taken_at,
           'latitude', p.latitude, 'longitude', p.longitude) order by p.taken_at) from public.delivery_proofs p where p.job_id = p_job), '[]');
end;
$$;

-- A manager or the delivery admin can see the failed-attempt log.
create function public.delivery_verify_log_list(p_job uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare j public.delivery_jobs;
begin
  select * into j from public.delivery_jobs where id = p_job;
  if not found or not (public.is_delivery_admin() or (j.company_id is not null and public.is_delivery_manager(j.company_id))) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', l.created_at, 'purpose', l.purpose, 'ok', l.ok, 'reason', l.reason, 'actor_id', l.actor_id) order by l.id)
                     from public.delivery_verify_log l where l.job_id = p_job), '[]');
end;
$$;

revoke execute on function public.delivery_hash(text, text), public.delivery_random_pin(), public.delivery_code_issue(uuid, text),
  public.delivery_code_check(uuid, text, text, text), public.delivery_assigned_driver(uuid), public.delivery_collect_verify(uuid, text, text),
  public.delivery_start_transit(uuid), public.delivery_complete_verify(uuid, text, text),
  public.delivery_proof_add(uuid, text, text, numeric, numeric), public.delivery_proof_list(uuid), public.delivery_verify_log_list(uuid)
  from public, anon, authenticated;
grant execute on function public.delivery_code_issue(uuid, text), public.delivery_collect_verify(uuid, text, text), public.delivery_start_transit(uuid),
  public.delivery_complete_verify(uuid, text, text), public.delivery_proof_add(uuid, text, text, numeric, numeric),
  public.delivery_proof_list(uuid), public.delivery_verify_log_list(uuid) to authenticated;
