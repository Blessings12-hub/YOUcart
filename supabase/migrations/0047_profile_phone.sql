-- 0047: a private phone number on each account, typed in by the person inside the app. No SMS is sent and nothing is
-- verified: it is only a number the person says is theirs, for the team and (later) delivery to reach them.
--
-- It lives in its own table that NO app user can read or write directly (row level security on, no policies).
-- The two functions below are the only way in, and each only ever touches the caller's own row.
-- When an account is deleted (profiles.deleted_at is set) the number is erased by a trigger.

create table public.profile_contacts (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  phone text not null check (phone ~ '^\+260[79][0-9]{8}$'),
  updated_at timestamptz not null default now()
);
alter table public.profile_contacts enable row level security;
revoke all on public.profile_contacts from anon, authenticated;

-- Returns the caller's saved number, or null when none is saved.
create function public.my_phone() returns text
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  return (select c.phone from public.profile_contacts c where c.user_id = uid);
end $$;

-- Saves the caller's number. An empty value removes it. The number must be a Zambian mobile number in the form +260XXXXXXXXX.
create function public.set_my_phone(p_phone text) returns text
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
  if clean !~ '^\+260[79][0-9]{8}$' then
    raise exception 'Type a Zambian mobile number, for example 0977 123 456.' using errcode = 'check_violation';
  end if;
  insert into public.profile_contacts (user_id, phone) values (uid, clean)
  on conflict (user_id) do update set phone = excluded.phone, updated_at = now();
  return clean;
end $$;

revoke all on function public.my_phone() from public, anon;
revoke all on function public.set_my_phone(text) from public, anon;
grant execute on function public.my_phone() to authenticated;
grant execute on function public.set_my_phone(text) to authenticated;

-- Erase the number the moment an account is marked deleted.
create function public.profile_contacts_erase() returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  delete from public.profile_contacts where user_id = new.id;
  return new;
end $$;
revoke all on function public.profile_contacts_erase() from public, anon, authenticated;

create trigger profiles_erase_phone
after update of deleted_at on public.profiles
for each row when (new.deleted_at is not null and old.deleted_at is null)
execute function public.profile_contacts_erase();
