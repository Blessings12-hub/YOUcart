-- 0098: a technical admin can no longer give themselves more roles or permissions.
--
-- Before: grant_admin_role() and grant_staff_permission() let a technical admin name ANY person, including themselves.
-- One person alone could therefore appoint themselves finance or moderator. Now they must name someone else, so another
-- technical admin (or the owner, through the database) is needed to widen a person's power. Every grant is still audited.

create or replace function public.grant_admin_role(p_user uuid, p_role public.admin_role)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_user = (select auth.uid()) then
    raise exception 'You cannot give yourself a role. Ask another technical admin.' using errcode = 'check_violation';
  end if;

  insert into public.admin_roles (user_id, role, granted_by)
  values (p_user, p_role, (select auth.uid()))
  on conflict do nothing;

  perform public.write_audit('admin_role.granted', 'user', p_user::text, jsonb_build_object('role', p_role));
end;
$$;

create or replace function public.grant_staff_permission(p_user uuid, p_permission text, p_reason text default null)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_user = (select auth.uid()) then
    raise exception 'You cannot give yourself a permission. Ask another technical admin.' using errcode = 'check_violation';
  end if;
  if p_permission in ('support.access', 'moderation.access', 'finance.access') then
    raise exception 'Access to this department comes from appointing the role.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.admin_roles where user_id = p_user) then
    raise exception 'That person is not staff.' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.staff_permissions where key = p_permission) then
    raise exception 'Unknown permission.' using errcode = 'check_violation';
  end if;
  insert into public.staff_permission_overrides (user_id, permission, effect, reason, set_by)
  values (p_user, p_permission, 'grant', left(p_reason, 300), (select auth.uid()))
  on conflict (user_id, permission) do update set effect = 'grant', reason = excluded.reason, set_by = excluded.set_by, set_at = now();
  perform public.write_audit('staff_permission.granted', 'user', p_user::text, jsonb_build_object('permission', p_permission, 'reason', left(p_reason, 300)));
end;
$$;
