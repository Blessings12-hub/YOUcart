-- Staff alerts and customer notices are two separate inboxes.
--   * Staff alerts (category 'staff') are only created for people who hold a staff role, and only staff
--     (signed in with two-factor) can read them. Buyers, sellers and businesses never see them.
--   * Everything else is a customer notice. The customer inbox and its unread number leave staff alerts out,
--     and the staff inbox shows staff alerts only, so staff do not see customers' orders or messages mixed in.

-- Who may read: your own rows, and the staff category only while you are staff.
drop policy if exists notifications_own_read on public.notifications;
create policy notifications_own_read on public.notifications
  for select to authenticated
  using (user_id = (select auth.uid()) and (category <> 'staff' or public.is_staff()));

-- Staff alerts are never created for someone without a staff role.
create or replace function public.notify(
  p_user uuid, p_category text, p_type text, p_title text, p_body text, p_link text, p_dedupe text
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  pref public.notification_preferences;
  want_in_app boolean := true;
  want_push boolean := true;
  want_email boolean := false;
  want_sms boolean := false;
  new_id uuid;
  gap integer := public.setting_numeric('notifications.message_push_gap_seconds', 15)::integer;
begin
  if p_user is null or not exists (select 1 from public.profiles where id = p_user) then
    return null;
  end if;
  if p_category = 'staff' and not exists (select 1 from public.admin_roles r where r.user_id = p_user) then
    return null;
  end if;

  select * into pref from public.notification_preferences where user_id = p_user and category = p_category;
  if found then
    want_in_app := pref.in_app; want_push := pref.push; want_email := pref.email; want_sms := pref.sms;
  end if;
  if p_category = 'account' then
    want_in_app := true; want_push := true;
  end if;
  if not want_in_app then
    return null;
  end if;

  insert into public.notifications (user_id, category, type, title, body, link, dedupe_key)
  values (p_user, p_category, p_type, left(p_title, 120), left(p_body, 300), p_link, p_dedupe)
  on conflict (user_id, dedupe_key) do nothing
  returning id into new_id;
  if new_id is null then
    return null;
  end if;

  if want_push and not (
    p_type = 'message.new' and exists (
      select 1 from public.notifications o
       where o.user_id = p_user and o.type = p_type and o.link is not distinct from p_link
         and o.read_at is null and o.id <> new_id and o.created_at > now() - make_interval(secs => gap))
  ) then
    insert into public.notification_deliveries (notification_id, channel, push_token_id)
    select new_id, 'push', t.id from public.push_tokens t where t.user_id = p_user and t.disabled_at is null;
  end if;

  if want_email and public.setting_numeric('notifications.email_enabled', 0) = 1
     and exists (select 1 from auth.users u where u.id = p_user and u.email is not null and u.email_confirmed_at is not null) then
    insert into public.notification_deliveries (notification_id, channel) values (new_id, 'email');
  end if;
  if want_sms and public.setting_numeric('notifications.sms_enabled', 0) = 1
     and exists (select 1 from auth.users u where u.id = p_user and u.phone is not null and u.phone_confirmed_at is not null) then
    insert into public.notification_deliveries (notification_id, channel) values (new_id, 'sms');
  end if;

  return new_id;
end;
$$;

-- Unread number: 'staff' for the staff inbox, 'customer' for everyone else's. Without an argument it is the customer number.
drop function if exists public.unread_notification_count();
create function public.unread_notification_count(p_audience text default 'customer')
returns integer
language sql stable security definer set search_path = ''
as $$
  select case
    when p_audience = 'staff' then
      case when public.is_staff() then
        (select count(*)::integer from public.notifications where user_id = (select auth.uid()) and read_at is null and category = 'staff')
      else 0 end
    else
      (select count(*)::integer from public.notifications where user_id = (select auth.uid()) and read_at is null and category <> 'staff')
  end;
$$;

-- "Mark all as read" with no category means all customer notices; staff alerts are cleared only by asking for 'staff'.
create or replace function public.mark_all_notifications_read(p_category text default null)
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  n integer;
begin
  if p_category = 'staff' and not public.is_staff() then
    return 0;
  end if;
  update public.notifications set read_at = now()
   where user_id = (select auth.uid()) and read_at is null
     and case when p_category is null then category <> 'staff' else category = p_category end;
  get diagnostics n = row_count;
  return n;
end;
$$;

revoke all on function public.unread_notification_count(text) from public, anon;
grant execute on function public.unread_notification_count(text) to authenticated;
