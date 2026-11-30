-- 0045: small hardening found by the pre-launch security review.
-- 1. A helper function had no fixed search_path (Supabase security warning).
-- 2. Two staff-only functions were callable by signed-out visitors. They already refuse non-staff inside, this closes the door as well.

create or replace function public.staff_role_access_key(p_role public.admin_role)
returns text
language sql immutable set search_path = ''
as $$
  select case p_role when 'support' then 'support.access' when 'moderator' then 'moderation.access'
                     when 'finance' then 'finance.access' when 'media' then 'media.access' else null end;
$$;

revoke execute on function public.mark_risk_flag_reviewed(uuid), public.set_review_hidden(uuid, boolean, text) from public, anon;
grant execute on function public.mark_risk_flag_reviewed(uuid), public.set_review_hidden(uuid, boolean, text) to authenticated;
