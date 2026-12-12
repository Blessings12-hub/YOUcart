-- Chat alerts: every message now gets its own push, except a rapid burst.
-- Before, a second message from the same chat was held back for 5 MINUTES while the first was unread, so follow-ups
-- never reached the phone. Now only messages sent within 15 SECONDS of an unread one are folded into it (a person typing
-- several lines in a row makes one alert). Staff can change it: notifications.message_push_gap_seconds (0 = every message).
insert into public.platform_settings (key, value, note) values
  ('notifications.message_push_gap_seconds', '15', 'A second chat push for the same chat within this many seconds of an unread one is folded into it. 0 = push every message.')
on conflict (key) do nothing;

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
