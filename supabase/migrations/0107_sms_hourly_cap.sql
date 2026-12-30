-- 0107: an hourly cap on text message codes for the whole app (stops "SMS pumping" bursts).
--
-- The daily cap (300) could be used up in a few minutes by bots. This adds a cap per hour as well:
--   * sms.max_per_hour: most codes sent in total in one hour (default 60)
-- When it is reached the hook answers 'day_limit', which the Send SMS function already refuses, so the new cap is safe
-- even before the function is redeployed.

insert into public.platform_settings (key, value, note) values
  ('sms.max_per_hour', '60', 'Most SMS codes sent in total in one hour. Stops a burst of fake requests from using up your SMS credit. Raise it only when real sign-ups need it.')
on conflict (key) do nothing;

create or replace function public.sms_hook_allow(p_phone text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  h text := encode(sha256(convert_to(coalesce(p_phone, ''), 'utf8')), 'hex');
  per_phone integer := greatest(1, public.setting_numeric('sms.max_per_phone_hour', 3)::integer);
  per_hour integer := greatest(1, public.setting_numeric('sms.max_per_hour', 60)::integer);
  per_day integer := greatest(1, public.setting_numeric('sms.max_per_day', 300)::integer);
begin
  if coalesce(p_phone, '') = '' then
    raise exception 'A phone number is needed.' using errcode = 'invalid_parameter_value';
  end if;
  perform pg_advisory_xact_lock(hashtext('sms_hook_allow'));
  delete from public.sms_hook_log where created_at < now() - interval '2 days';
  if (select count(*) from public.sms_hook_log where phone_hash = h and created_at > now() - interval '1 hour') >= per_phone then
    return 'phone_limit';
  end if;
  if (select count(*) from public.sms_hook_log where created_at > now() - interval '1 hour') >= per_hour then
    return 'day_limit';
  end if;
  if (select count(*) from public.sms_hook_log where created_at > now() - interval '24 hours') >= per_day then
    return 'day_limit';
  end if;
  insert into public.sms_hook_log (phone_hash) values (h);
  return 'ok';
end $$;
revoke all on function public.sms_hook_allow(text) from public, anon, authenticated;
grant execute on function public.sms_hook_allow(text) to service_role;
