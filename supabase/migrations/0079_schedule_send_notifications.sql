-- Sends queued push alerts: once a minute the database asks the send-notifications Edge Function to run.
-- It needs two Vault secrets on each project, created by hand and never stored in this repository:
--   notify_url    the function address, https://<project-ref>.supabase.co/functions/v1/send-notifications
--   notify_secret the same text as the Edge Function secret NOTIFY_SECRET
-- Until both exist the timer does nothing. It never raises an error, so a missing setting cannot break anything else.

do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_net') then
    create extension if not exists pg_net;
  end if;
end;
$$;

create or replace function public.send_notifications_tick()
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_url text;
  v_secret text;
begin
  begin
    execute $q$select decrypted_secret from vault.decrypted_secrets where name = 'notify_url'$q$ into v_url;
    execute $q$select decrypted_secret from vault.decrypted_secrets where name = 'notify_secret'$q$ into v_secret;
  exception when others then
    return;
  end;
  if coalesce(v_url, '') = '' or coalesce(v_secret, '') = '' then
    return;
  end if;
  begin
    execute $q$select net.http_post(
        url := $1,
        headers := jsonb_build_object('content-type', 'application/json', 'x-worker-secret', $2),
        body := '{}'::jsonb,
        timeout_milliseconds := 20000)$q$
      using v_url, v_secret;
  exception when others then
    return;
  end;
end;
$$;

revoke all on function public.send_notifications_tick() from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    if not exists (select 1 from cron.job where jobname = 'zedmarket-send-notifications') then
      perform cron.schedule('zedmarket-send-notifications', '* * * * *', 'select public.send_notifications_tick()');
    end if;
  end if;
end;
$$;
