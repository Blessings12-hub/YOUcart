-- 0074: a spending guard for text message codes ("SMS pumping").
--
-- Every code the Send SMS hook delivers costs paid credit. Someone could ask for codes again and again, or for many
-- different numbers, and run up the bill. Supabase Auth has its own limits (a dashboard setting), and this is a second
-- lock that YOU control from the platform settings:
--   * at most sms.max_per_phone_hour codes to one number in an hour (default 3)
--   * at most sms.max_per_day codes in total in 24 hours (default 300)
-- Numbers are stored only as a one-way hash, and the log is trimmed to two days.

insert into public.platform_settings (key, value, note) values
  ('sms.max_per_phone_hour', '3', 'Most SMS codes sent to one phone number in an hour. Protects your SMS credit.'),
  ('sms.max_per_day', '300', 'Most SMS codes sent in total in 24 hours. Protects your SMS credit. Raise it only when real sign-ups need it.')
on conflict (key) do nothing;

create table public.sms_hook_log (
  id bigint generated always as identity primary key,
  phone_hash text not null,
  created_at timestamptz not null default now()
);
create index sms_hook_log_phone_idx on public.sms_hook_log (phone_hash, created_at);
create index sms_hook_log_time_idx on public.sms_hook_log (created_at);
alter table public.sms_hook_log enable row level security;
revoke all on public.sms_hook_log from public, anon, authenticated;

-- Called by the send-sms Edge Function (service role only) before it pays for a text. Answers 'ok', 'phone_limit' or
-- 'day_limit'. Asking and getting 'ok' counts as one send.
create function public.sms_hook_allow(p_phone text) returns text
language plpgsql security definer set search_path = ''
as $$
declare
  h text := encode(sha256(convert_to(coalesce(p_phone, ''), 'utf8')), 'hex');
  per_phone integer := greatest(1, public.setting_numeric('sms.max_per_phone_hour', 3)::integer);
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
  if (select count(*) from public.sms_hook_log where created_at > now() - interval '24 hours') >= per_day then
    return 'day_limit';
  end if;
  insert into public.sms_hook_log (phone_hash) values (h);
  return 'ok';
end $$;
revoke all on function public.sms_hook_allow(text) from public, anon, authenticated;
grant execute on function public.sms_hook_allow(text) to service_role;
