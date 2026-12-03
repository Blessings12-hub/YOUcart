-- Retention that runs, and account deletion that removes everything the Privacy Notice says it removes.
--
-- What this adds
--   * public.run_retention_jobs(): one call that runs every purge described in the Privacy Notice and returns what it did.
--     Granted to service_role only.
--   * public.retention_scrub_applications(): numbers typed into old rejected applications (ID number, address, tax number)
--     are removed once the application's documents are past their retention date.
--   * account_delete() also removes the private telephone number, invite code and marketing choice, clears the identity numbers
--     and addresses typed into the person's applications, and puts any remaining uploaded documents on a 30-day clock.
--   * Scheduling: if the database has pg_cron, a daily job is created. If it has not, nothing is scheduled by this file and the
--     GitHub workflow "Run retention jobs" (see .github/workflows/retention-jobs.yml) is the way it runs. Deleting the actual
--     document FILES from storage needs the Edge Function `retention-worker` because SQL cannot remove stored files.

create function public.retention_scrub_applications()
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  rejected_days integer := public.setting_numeric('retention.verification_rejected_days', 30)::integer;
  n integer := 0;
  k integer;
begin
  update public.seller_application_private p set id_number = null, residential_address = null
    from public.seller_applications a
   where a.id = p.application_id and a.status in ('rejected', 'closed')
     and a.decided_at is not null and a.decided_at < now() - make_interval(days => rejected_days)
     and (p.id_number is not null or p.residential_address is not null)
     and not exists (select 1 from public.seller_applications b where b.user_id = a.user_id and b.status in ('submitted', 'under_review', 'approved', 'suspended', 'additional_information_required'));
  get diagnostics k = row_count; n := n + k;
  update public.business_application_private p set tpin = null, rep_id_number = null
    from public.business_applications a
   where a.id = p.application_id and a.status in ('rejected', 'closed')
     and a.decided_at is not null and a.decided_at < now() - make_interval(days => rejected_days)
     and (p.tpin is not null or p.rep_id_number is not null);
  get diagnostics k = row_count; n := n + k;
  return n;
end;
$$;

create function public.run_retention_jobs()
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  result jsonb := '{}'::jsonb;
  n integer;
begin
  perform public.purge_expired_data();
  result := result || jsonb_build_object('purge_expired_data', 'done');
  select public.purge_old_listing_views() into n;
  result := result || jsonb_build_object('listing_views_deleted', n);
  select public.purge_old_notifications() into n;
  result := result || jsonb_build_object('notifications_deleted', n);
  select public.purge_old_client_errors() into n;
  result := result || jsonb_build_object('crash_reports_deleted', n);
  perform public.purge_old_birthday_access_logs();
  result := result || jsonb_build_object('birthday_logs', 'done');
  select public.retention_scrub_applications() into n;
  result := result || jsonb_build_object('application_numbers_cleared', n);
  select count(*) into n from public.verification_documents where deleted_at is null and purge_after is not null and purge_after <= now();
  result := result || jsonb_build_object('documents_waiting_for_file_deletion', n);
  perform public.write_audit('retention.run', 'system', 'retention', result);
  return result;
end;
$$;

revoke execute on function public.retention_scrub_applications(), public.run_retention_jobs() from public, anon, authenticated;
grant execute on function public.retention_scrub_applications(), public.run_retention_jobs() to service_role;

create or replace function public.account_delete(p_reason text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  prof public.profiles;
  open_orders integer;
  biz record;
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  select * into prof from public.profiles where id = uid for update;
  if not found or prof.deleted_at is not null then
    raise exception 'This account is already deleted.' using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.admin_roles where user_id = uid) then
    raise exception 'Staff accounts are removed by a technical administrator, not here.' using errcode = 'check_violation';
  end if;

  select count(*) into open_orders from public.orders
   where (buyer_id = uid or seller_id = uid) and status in ('requested', 'confirmed', 'disputed');
  if open_orders > 0 then
    raise exception 'Finish or cancel your % open order(s) first, then delete your account.', open_orders using errcode = 'check_violation';
  end if;

  -- Businesses you own are deleted first (their own checks apply), then your selling account.
  for biz in select id from public.businesses where owner_id = uid loop
    perform public.business_close(biz.id, 'Owner deleted their account');
  end loop;
  if prof.seller_status <> 'none' then
    begin
      perform public.seller_account_close('Account deleted');
    exception when others then
      -- A revoked seller cannot close the selling account; the account is still deleted and the revoked state stays on record.
      null;
    end;
  end if;

  -- Personal details and private lists go. Orders, chats, reviews and verification history stay, under a neutral name.
  update public.profiles
     set display_name = 'Deleted user', bio = null, avatar_path = null, location_id = null, deleted_at = now()
   where id = uid;
  delete from public.saved_addresses where user_id = uid;
  delete from public.favourites where user_id = uid;
  delete from public.saved_searches where user_id = uid;
  delete from public.listing_views where viewer_id = uid;
  delete from public.push_tokens where user_id = uid;
  delete from public.notification_preferences where user_id = uid;
  delete from public.notifications where user_id = uid;

  -- Added in 0057: the private telephone number, invite code, marketing choice and the identity numbers and addresses typed
  -- into applications go too. Uploaded documents are already on the retention clock (selling and business closure above).
  delete from public.profile_contacts where user_id = uid;
  delete from public.referral_codes where user_id = uid;
  delete from public.marketing_consents where user_id = uid;
  update public.seller_application_private set id_number = null, residential_address = null
   where application_id in (select id from public.seller_applications where user_id = uid);
  update public.business_application_private set tpin = null, rep_id_number = null, rep_phone = null
   where application_id in (select id from public.business_applications where user_id = uid);
  update public.verification_documents set purge_after = least(coalesce(purge_after, now() + interval '30 days'), now() + interval '30 days')
   where owner_id = uid and deleted_at is null;

  -- Switch sign-in off and remove the email and phone, when the auth tables allow it (they do on Supabase).
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'banned_until') then
    execute format($f$update auth.users set banned_until = 'infinity', email = %L, phone = null, raw_user_meta_data = '{}'::jsonb where id = %L$f$,
                   'deleted-' || uid || '@deleted.invalid', uid);
  else
    update auth.users set email = 'deleted-' || uid || '@deleted.invalid', phone = null, raw_user_meta_data = '{}'::jsonb where id = uid;
  end if;

  perform public.write_audit('account.deleted', 'profile', uid::text, jsonb_build_object('reason', why));
end;
$$;

revoke execute on function public.account_delete(text) from public, anon;
grant execute on function public.account_delete(text) to authenticated;

-- Daily schedule, only where pg_cron exists. Never fails the migration.
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    begin
      create extension if not exists pg_cron;
      perform cron.schedule('youcart-retention', '17 3 * * *', 'select public.run_retention_jobs()');
      raise notice 'Scheduled youcart-retention with pg_cron.';
    exception when others then
      raise notice 'Could not schedule with pg_cron (%). Use the GitHub workflow instead.', sqlerrm;
    end;
  else
    raise notice 'pg_cron is not available here. Use the GitHub workflow "Run retention jobs".';
  end if;
end $$;
