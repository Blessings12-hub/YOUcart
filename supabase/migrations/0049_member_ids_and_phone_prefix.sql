-- 0049: ID numbers for users, staff, sellers and businesses; and Zambian mobile numbers that start +2605 are accepted.
--
-- ID numbers (plain, readable over the phone, never reused, never changed):
--   USR-000123  every account                    STF-000007  staff (given the first time someone gets a staff role)
--   SLR-000045  sellers (first time they list)   BIZ-000012  every business
-- Numbers come from counters, so two people can never get the same one, and a number is never handed out twice, even after
-- an account or business is deleted. An ID number only identifies; knowing one gives no access to anything.
-- Who can see them: you see your own. Anyone can see a seller's or a business's number (to quote it in a report or a message).
-- Staff who handle people (support and moderators) can search by number. USR and STF numbers are never shown publicly.

create sequence public.member_seq_user;
create sequence public.member_seq_staff;
create sequence public.member_seq_seller;
create sequence public.member_seq_business;
revoke all on sequence public.member_seq_user, public.member_seq_staff, public.member_seq_seller, public.member_seq_business from public, anon, authenticated;

create table public.member_ids (
  code text primary key,
  kind text not null check (kind in ('user', 'staff', 'seller', 'business')),
  subject_id uuid not null,          -- the profile (user, staff, seller) or the business
  assigned_at timestamptz not null default now(),
  unique (kind, subject_id)
);
-- No foreign key on purpose: a number stays reserved even if the account or business is later removed.
alter table public.member_ids enable row level security;
revoke all on public.member_ids from anon, authenticated;

-- "usr 123", "USR-000123" and "usr000123" all become USR-000123. Anything else gives null.
create function public.member_code_normalise(p_text text) returns text
language sql immutable set search_path = ''
as $$
  select case when m is null then null else m[1] || '-' || lpad(m[2], greatest(6, length(m[2])), '0') end
    from (select regexp_match(upper(btrim(coalesce(p_text, ''))), '^(USR|STF|SLR|BIZ)[- ]?([0-9]{1,9})$') as m) x
$$;

-- Gives the subject its number the first time, and the same number every time after.
create function public.member_id_assign(p_kind text, p_subject uuid) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_code text;
  v_n bigint;
begin
  select code into v_code from public.member_ids where kind = p_kind and subject_id = p_subject;
  if found then return v_code; end if;
  v_n := case p_kind
    when 'user' then nextval('public.member_seq_user')
    when 'staff' then nextval('public.member_seq_staff')
    when 'seller' then nextval('public.member_seq_seller')
    when 'business' then nextval('public.member_seq_business')
    else null end;
  if v_n is null then
    raise exception 'Unknown kind of ID number.' using errcode = 'invalid_parameter_value';
  end if;
  v_code := case p_kind when 'user' then 'USR' when 'staff' then 'STF' when 'seller' then 'SLR' else 'BIZ' end
            || '-' || lpad(v_n::text, greatest(6, length(v_n::text)), '0');
  insert into public.member_ids (code, kind, subject_id) values (v_code, p_kind, p_subject)
  on conflict (kind, subject_id) do nothing;
  -- If two requests raced, one number is simply skipped and both get the one that was stored.
  select code into v_code from public.member_ids where kind = p_kind and subject_id = p_subject;
  return v_code;
end $$;
revoke all on function public.member_id_assign(text, uuid), public.member_code_normalise(text) from public, anon, authenticated;

-- Numbers for everyone who already exists, oldest first.
do $$
declare r record;
begin
  for r in select id from public.profiles order by created_at, id loop
    perform public.member_id_assign('user', r.id);
  end loop;
  for r in select user_id from public.admin_roles group by user_id order by min(granted_at), user_id loop
    perform public.member_id_assign('staff', r.user_id);
  end loop;
  for r in select seller_id as id from public.listings group by seller_id order by min(created_at), seller_id loop
    perform public.member_id_assign('seller', r.id);
  end loop;
  for r in select user_id as id from public.seller_applications where status = 'approved' group by user_id order by min(created_at), user_id loop
    perform public.member_id_assign('seller', r.id);
  end loop;
  for r in select id from public.businesses order by created_at, id loop
    perform public.member_id_assign('business', r.id);
  end loop;
end $$;

-- From now on, numbers are given automatically.
create function public.member_ids_on_profile() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform public.member_id_assign('user', new.id); return new; end $$;
create function public.member_ids_on_staff() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform public.member_id_assign('staff', new.user_id); return new; end $$;
create function public.member_ids_on_listing() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform public.member_id_assign('seller', new.seller_id); return new; end $$;
create function public.member_ids_on_seller_approved() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform public.member_id_assign('seller', new.user_id); return new; end $$;
create function public.member_ids_on_business() returns trigger
language plpgsql security definer set search_path = ''
as $$ begin perform public.member_id_assign('business', new.id); return new; end $$;
revoke all on function public.member_ids_on_profile(), public.member_ids_on_staff(), public.member_ids_on_listing(),
  public.member_ids_on_seller_approved(), public.member_ids_on_business() from public, anon, authenticated;

create trigger member_ids_profile after insert on public.profiles for each row execute function public.member_ids_on_profile();
create trigger member_ids_staff after insert on public.admin_roles for each row execute function public.member_ids_on_staff();
create trigger member_ids_listing after insert on public.listings for each row execute function public.member_ids_on_listing();
create trigger member_ids_seller_ins after insert on public.seller_applications for each row when (new.status = 'approved') execute function public.member_ids_on_seller_approved();
create trigger member_ids_seller_upd after update of status on public.seller_applications for each row when (new.status = 'approved') execute function public.member_ids_on_seller_approved();
create trigger member_ids_business after insert on public.businesses for each row execute function public.member_ids_on_business();

-- Your own numbers: your account, staff number if you are staff, seller number if you sell, and your businesses.
create function public.my_member_ids() returns table (kind text, code text, name text)
language plpgsql stable security definer set search_path = ''
as $$
declare uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select m.kind, m.code, null::text
      from public.member_ids m
     where m.subject_id = uid and m.kind in ('user', 'staff', 'seller')
    union all
    select m.kind, m.code, b.name
      from public.member_ids m
      join public.businesses b on b.id = m.subject_id
     where m.kind = 'business'
       and (b.owner_id = uid or exists (select 1 from public.business_members bm where bm.business_id = b.id and bm.user_id = uid))
     order by 1, 2;
end $$;

-- A seller's or a business's number, for their public page. User and staff numbers are never given out here.
create function public.public_member_code(p_kind text, p_subject uuid) returns text
language sql stable security definer set search_path = ''
as $$
  select m.code from public.member_ids m where m.kind = p_kind and m.kind in ('seller', 'business') and m.subject_id = p_subject
$$;

-- For staff who handle people: the numbers that belong to one account (and the businesses it owns).
create function public.staff_member_codes(p_user uuid) returns table (kind text, code text, name text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.trust_can_read() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select m.kind, m.code, null::text from public.member_ids m where m.subject_id = p_user and m.kind in ('user', 'staff', 'seller')
    union all
    select m.kind, m.code, b.name from public.member_ids m join public.businesses b on b.id = m.subject_id
     where m.kind = 'business' and b.owner_id = p_user
     order by 1, 2;
end $$;

revoke all on function public.my_member_ids(), public.public_member_code(text, uuid), public.staff_member_codes(uuid) from public, anon;
grant execute on function public.my_member_ids(), public.staff_member_codes(uuid) to authenticated;
grant execute on function public.public_member_code(text, uuid) to anon, authenticated;

-- Staff search for a person (Users and trust) now also understands ID numbers.
create or replace function public.trust_users(
  p_filter text default 'all',
  p_search text default null,
  p_limit integer default 30,
  p_offset integer default 0
)
returns table (
  id uuid,
  display_name text,
  verification_level public.verification_level,
  account_state public.account_state,
  joined_at timestamptz,
  state_reason text,
  state_changed_at timestamptz
)
language plpgsql stable security definer set search_path = ''
as $$
declare
  lim integer := least(greatest(coalesce(p_limit, 30), 1), 100);
  off integer := greatest(coalesce(p_offset, 0), 0);
  term text := lower(btrim(coalesce(p_search, '')));
  v_code text := public.member_code_normalise(p_search);
begin
  if not public.trust_can_read() then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_filter not in ('all', 'verified', 'suspended', 'restricted') then
    raise exception 'Filter must be all, verified, suspended or restricted.' using errcode = 'invalid_parameter_value';
  end if;

  return query
    select p.id, p.display_name, p.verification_level, p.account_state, p.created_at,
           last_change.metadata ->> 'reason', last_change.created_at
      from public.profiles p
      left join lateral (
        select a.metadata, a.created_at
          from public.audit_logs a
         where a.action = 'account.state_changed' and a.target_id = p.id::text
         order by a.id desc limit 1
      ) last_change on p.account_state <> 'active'
     where (p_filter = 'all'
            or (p_filter = 'verified' and p.verification_level = 'identity_verified')
            or (p_filter = 'suspended' and p.account_state = 'suspended')
            or (p_filter = 'restricted' and p.account_state = 'restricted'))
       and (term = ''
            or strpos(lower(p.display_name), term) > 0
            -- an ID number (USR-000123, STF-, SLR-, BIZ-) finds the person it belongs to; a BIZ number finds the business owner
            or (v_code is not null and exists (
                  select 1 from public.member_ids m
                   where m.code = v_code
                     and (m.subject_id = p.id
                          or (m.kind = 'business' and exists (select 1 from public.businesses b where b.id = m.subject_id and b.owner_id = p.id))))))
     order by case when p_filter in ('suspended', 'restricted') then last_change.created_at end desc nulls last,
              p.created_at desc
     limit lim offset off;
end;
$$;

-- ===== Zambian mobile numbers: +2605xx are accepted along with +2607xx and +2609xx (0047 only allowed 7 and 9) =====
alter table public.profile_contacts drop constraint profile_contacts_phone_check;
alter table public.profile_contacts add constraint profile_contacts_phone_check check (phone ~ '^\+260[579][0-9]{8}$');

create or replace function public.set_my_phone(p_phone text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  clean text := nullif(btrim(coalesce(p_phone, '')), '');
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if exists (select 1 from public.profiles where id = uid and deleted_at is not null) then
    raise exception 'This account is deleted.' using errcode = 'check_violation';
  end if;
  if clean is null then
    delete from public.profile_contacts where user_id = uid;
    return null;
  end if;
  if clean !~ '^\+260[579][0-9]{8}$' then
    raise exception 'Type a Zambian mobile number, for example 0977 123 456.' using errcode = 'check_violation';
  end if;
  insert into public.profile_contacts (user_id, phone) values (uid, clean)
  on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  return clean;
end $$;
