-- Security probe: a signed-in person with NO staff role, NO business and NO orders calls every SECURITY DEFINER
-- function that signed-in users may run, using harmless made-up arguments. A function that answers with real data
-- (or does something and says nothing) is listed. The test fails if a function is listed that is not on the
-- allow-list below, so a new function that forgets its permission check is caught the day it is added.
-- It cannot prove a function is safe (a function could behave differently for a real record), it catches the
-- common mistake: no check at all.
begin;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000f1', 'probe@example.test', '{"display_name":"Probe"}');

create schema zm_probe;
grant usage on schema zm_probe to authenticated;
create table zm_probe.found (fn text, args text, outcome text);
grant insert on zm_probe.found to authenticated;

-- Functions that are meant to answer any signed-in person. Each was read and judged harmless: they return only the
-- caller's own data, public settings or public lists. Add to this list only after reading the function.
create table zm_probe.allowed (fn text primary key);
insert into zm_probe.allowed values
  ('payments_enabled'), ('notification_channels'), ('seller_agreement_current'), ('seller_plans_list'), ('moderation_reason_list'), ('verification_request_options'), ('my_profile_status'), ('account_can_post'), ('account_delete'), ('app_environment'), ('assistant_check'), ('assistant_status'), ('cart_remove_item'), ('cart_set'), ('clear_recently_viewed'), ('delivery_track_view'), ('delivery_my_access'), ('feature_flags'), ('legal_documents_current'), ('legal_pending'), ('location_label'), ('marketing_consent_set'), ('my_fees'), ('my_member_ids'), ('my_notification_settings'), ('my_staff_vote_access'), ('open_provinces'), ('presence_ping'), ('presence_set_hidden'), ('promotion_prices'), ('record_listing_view'), ('referral_code_mine'), ('report_client_error'), ('seller_application_mine'), ('seller_application_save'), ('seller_application_withdraw'), ('unregister_push_token');

create function zm_probe.arg_literal(p_type oid) returns text language plpgsql as $$
declare t text := format_type(p_type, null); lbl text;
begin
  if t = 'uuid' then return quote_literal(gen_random_uuid()::text) || '::uuid';
  elsif t in ('text', 'character varying') then return quote_literal('x') || '::text';
  elsif t in ('integer', 'smallint', 'bigint') then return '1::' || t;
  elsif t in ('numeric', 'double precision', 'real') then return '1::' || t;
  elsif t = 'boolean' then return 'false';
  elsif t = 'date' then return 'current_date';
  elsif t in ('jsonb', 'json') then return quote_literal('[]') || '::' || t;
  elsif t like '%[]' then return quote_literal('{}') || '::' || t;
  elsif exists (select 1 from pg_enum where enumtypid = p_type) then
    select enumlabel into lbl from pg_enum where enumtypid = p_type order by enumsortorder limit 1;
    return quote_literal(lbl) || '::' || t;
  end if;
  return 'null::' || t;
end $$;

do $$
declare r record; call_sql text; args text; n int; v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '00000000-0000-0000-0000-0000000000f1', 'role', 'authenticated', 'aal', 'aal1')::text, true);
  for r in
    select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) idargs, p.proargtypes::oid[] types, p.prorettype
    from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
    where ns.nspname = 'public' and p.prosecdef and p.prokind = 'f'
      and has_function_privilege('authenticated', p.oid, 'execute')
      and p.proname not in (select fn from zm_probe.allowed)
      and p.prorettype <> 'trigger'::regtype
    order by p.proname, p.oid
  loop
    select coalesce(string_agg(zm_probe.arg_literal(t), ', ' order by ord), '') into args from unnest(r.types) with ordinality as u(t, ord);
    call_sql := format('select count(*), max(left(s::text, 60)) from public.%I(%s) s', r.proname, args);
    begin
      execute 'set local role authenticated';
      execute call_sql into n, v;
      execute 'reset role';
      -- It answered. Empty answers (no rows, null, empty list/object, false) are harmless.
      if r.prorettype = 'void'::regtype then
        insert into zm_probe.found values (r.proname, r.idargs, 'ran without error (returns nothing)');
      elsif n > 0 and v is not null and v !~ '^\(?(null|\[\]|\{\}|f|false|0|"")?\)?$' and v <> '(1 row)' then
        insert into zm_probe.found values (r.proname, r.idargs, 'returned: ' || v);
      end if;
    exception when others then
      execute 'reset role';
      -- Refused or failed: good.
    end;
  end loop;
end $$;

select fn, args, outcome from zm_probe.found order by fn;
do $$ declare n int; begin
  select count(*) into n from zm_probe.found;
  if n > 0 then raise exception 'SECURITY: % function(s) answered a signed-in person with no role (see list above)', n; end if;
end $$;

-- Signed-out visitors: the list of SECURITY DEFINER functions they may run must not grow unnoticed.
do $$
declare extra text; expected text[] := array['app_environment','business_storefront_listings','compare_listings','feature_flags',
  'featured_listings_now','is_core_staff','legal_document','legal_document_versions','legal_documents_current','listing_delivery_info',
  'listing_is_reserved','listing_stock_info','location_distance_km','location_label','media_object_is_deleted','media_object_is_public',
  'media_public_announcements','open_provinces','promoted_listings_now','promotion_prices','province_open','public_member_code',
  'report_client_error','search_listings','search_listings_in_province','seller_reply_speed','staff_can','trending_listings'];
begin
  select string_agg(p.proname, ', ' order by p.proname) into extra
  from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace
  where ns.nspname = 'public' and p.prosecdef and p.prorettype <> 'trigger'::regtype
    and has_function_privilege('anon', p.oid, 'execute') and p.proname <> all (expected);
  if extra is not null then raise exception 'SECURITY: signed-out visitors can now run: % (read it, then add it to the expected list)', extra; end if;
end $$;
rollback;
