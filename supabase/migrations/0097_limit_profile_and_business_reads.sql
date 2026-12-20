-- 0097: stop every signed-in person reading private status columns of every profile, and unpublished businesses.
--
-- Before: any signed-in user could read account_state (suspended, under review...), seller_status, deleted_at and the
-- terms columns of ALL profiles, and every business row (owner, verification and publish state) including unpublished ones.
-- After:
--   * profiles: signed-in users can still read the public columns of everyone (name, about line, photo, area, level).
--     The status columns are read through two small functions: my_profile_status() (your own) and
--     staff_account_states() (staff only, two-step sign-in required, as is_staff() already demands).
--   * businesses: a row is readable when it is published, or you are a member or the owner, or you are staff.
--     The public shop pages keep working through the public_businesses view (it runs with its own rights).
-- Database functions that read these columns run as their owner and are not affected.

revoke select on public.profiles from authenticated, anon, public;
grant select (id, display_name, bio, avatar_path, location_id, verification_level, created_at, updated_at)
  on public.profiles to authenticated;

create function public.my_profile_status()
returns table (account_state text, seller_status text)
language sql stable security definer set search_path = ''
as $$
  select p.account_state::text, p.seller_status::text from public.profiles p where p.id = (select auth.uid());
$$;
revoke execute on function public.my_profile_status() from public, anon;
grant execute on function public.my_profile_status() to authenticated;

create function public.staff_account_states(p_ids uuid[])
returns table (user_id uuid, account_state text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not public.is_staff() then
    raise exception 'Staff only.' using errcode = '42501';
  end if;
  return query
    select p.id, p.account_state::text from public.profiles p where p.id = any (coalesce(p_ids, '{}'::uuid[])) limit 200;
end;
$$;
revoke execute on function public.staff_account_states(uuid[]) from public, anon;
grant execute on function public.staff_account_states(uuid[]) to authenticated;

drop policy businesses_read on public.businesses;
create policy businesses_read on public.businesses for select to authenticated
  using (
    publish_state = 'active'
    or owner_id = (select auth.uid())
    or public.is_business_member(id)
    or public.is_staff()
  );
