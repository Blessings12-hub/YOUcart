-- 0087: stop anyone asking whether two OTHER people have blocked each other.
-- users_blocked() answers only for the signed-in person's own blocks (or for staff, or for trusted server work).
create or replace function public.users_blocked(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select (auth.uid() is null or auth.uid() in (p_a, p_b) or public.is_staff())
     and exists (select 1 from public.blocks b
                  where (b.blocker_id = p_a and b.blocked_id = p_b) or (b.blocker_id = p_b and b.blocked_id = p_a));
$$;
