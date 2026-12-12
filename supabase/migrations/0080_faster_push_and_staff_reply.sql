-- 1. Push alerts go out sooner: the timer runs every 10 seconds instead of every minute (pg_cron 1.5 or newer),
--    and its own log is cleared every night so it does not grow.
do $$
begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      if exists (select 1 from cron.job where jobname = 'zedmarket-send-notifications') then
        perform cron.unschedule('zedmarket-send-notifications');
      end if;
      perform cron.schedule('zedmarket-send-notifications', '10 seconds', 'select public.send_notifications_tick()');
    exception when others then
      -- An older pg_cron without the seconds syntax: go back to once a minute.
      perform cron.schedule('zedmarket-send-notifications', '* * * * *', 'select public.send_notifications_tick()');
    end;
    if not exists (select 1 from cron.job where jobname = 'zedmarket-clear-cron-log') then
      perform cron.schedule('zedmarket-clear-cron-log', '31 3 * * *',
        $job$delete from cron.job_run_details where end_time < now() - interval '2 days'$job$);
    end if;
  end if;
end;
$$;

-- 2. A staff member can reply to a ticket nobody has taken yet. Replying takes it (same as pressing "Take this ticket").
--    Someone else's ticket, a ticket you escalated yourself and a finished ticket still refuse, as before.
create or replace function public.support_reply(p_ticket uuid, p_body text, p_internal boolean default false)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  t public.support_tickets;
begin
  t := public.support_work(p_ticket, false);
  if t.status in ('resolved', 'closed') then
    raise exception 'This ticket is finished. Reopening is up to the customer.' using errcode = 'check_violation';
  end if;
  if char_length(btrim(coalesce(p_body, ''))) < 1 then
    raise exception 'Write a message first.' using errcode = 'check_violation';
  end if;
  if t.assigned_to is null then
    if t.status = 'escalated' and t.escalated_by = uid then
      raise exception 'You escalated this ticket. Someone else needs to take it.' using errcode = 'insufficient_privilege';
    end if;
    update public.support_tickets
       set assigned_to = uid, status = case when status = 'open' then 'in_progress' else status end, updated_at = now()
     where id = t.id;
    perform public.support_log(t.id, 'claimed');
  elsif t.assigned_to is distinct from uid and not public.has_staff_role('tech_admin') then
    raise exception 'Someone else has this ticket. Ask them or a manager to pass it to you.' using errcode = 'insufficient_privilege';
  end if;
  insert into public.support_messages (ticket_id, author_id, author_role, body, internal)
  values (t.id, uid, 'staff', btrim(p_body), coalesce(p_internal, false));
  if not coalesce(p_internal, false) then
    update public.support_tickets
       set first_response_at = coalesce(first_response_at, now()),
           first_response_by = case when first_response_at is null then uid else first_response_by end,
           status = case when status in ('open', 'in_progress') then 'waiting_on_customer' else status end,
           updated_at = now()
     where id = t.id;
  else
    update public.support_tickets set updated_at = now() where id = t.id;
    perform public.support_log(t.id, 'internal_note');
  end if;
end;
$$;
