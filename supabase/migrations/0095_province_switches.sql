-- 0095: one on/off switch per province, so expansion is a tap on the Switches screen instead of a code change.
--
-- Lusaka is ON. The other nine provinces are OFF. While a province is OFF:
--   * its towns do not appear in any place picker (the app asks open_provinces()),
--   * nobody can post a listing, save an address, set a home town or add a branch there (a trigger refuses, with a clear message).
-- Things that already exist in a province that is later switched OFF stay visible and keep their town name; only NEW or CHANGED
-- places are refused. Province switches sit in the same list as the money switches and use the same reason + audit trail.
-- At least one province must stay ON, so the marketplace can never be closed by one wrong tap.

create function public.region_provinces() returns text[]
language sql immutable set search_path = ''
as $$ select array['Lusaka', 'Copperbelt', 'Central', 'Eastern', 'Luapula', 'Muchinga', 'Northern', 'North-Western', 'Southern', 'Western'] $$;

create function public.region_key(p_province text) returns text
language sql immutable set search_path = ''
as $$ select 'region.' || replace(lower(p_province), '-', '_') || '.enabled' $$;

insert into public.platform_settings (key, value, note)
select public.region_key(p),
       case when p = 'Lusaka' then '1'::jsonb else '0'::jsonb end,
       'Open ' || p || ' province: its towns can be chosen and listings can be posted there.'
from unnest(public.region_provinces()) p
on conflict (key) do nothing;

create function public.province_open(p_province text) returns boolean
language sql stable security definer set search_path = ''
as $$ select p_province is not null and p_province = any (public.region_provinces()) and public.feature_on(public.region_key(p_province)) $$;

-- Everyone (signed in or not) may ask which provinces are open: the pickers need it.
create function public.open_provinces() returns text[]
language sql stable security definer set search_path = ''
as $$ select coalesce(array_agg(p order by p), '{}') from unnest(public.region_provinces()) p where public.province_open(p) $$;
revoke all on function public.open_provinces() from public;
grant execute on function public.open_provinces() to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- The switch list now includes the provinces
-- ---------------------------------------------------------------------------

create or replace function public.feature_keys() returns text[]
language sql immutable set search_path = ''
as $$ select array['payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
                   'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled', 'auth.phone.enabled',
                   'sms.verification.enabled']
          || (select array_agg(public.region_key(p)) from unnest(public.region_provinces()) p) $$;

create or replace function public.feature_switches_status() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return (
    select jsonb_agg(jsonb_build_object('key', k.key, 'on', public.feature_on(k.key), 'label', k.label, 'needs', k.needs) order by k.ord)
    from (
      select * from (values
        (1, 'payments.enabled', 'Mobile money payments (MTN / Airtel)', 'A mobile money provider account and its technical details, plus legal review.'),
        (2, 'delivery.live_tracking.enabled', 'Live delivery tracking', 'A rider app or delivery partner that sends locations.'),
        (3, 'delivery.partner.enabled', 'Delivery partner', 'The partner''s name, how they report status, and their fees.'),
        (4, 'fees.commission.enabled', 'Seller commission', 'The percentage (planned 3 to 5), and how it is collected from sellers.'),
        (5, 'fees.buyer_service.enabled', 'Buyer service fee', 'The amount, and advice on how it must be described and taxed.'),
        (6, 'promotion.enabled', 'Paid listing promotion', 'The price per period.'),
        (7, 'ads.campaigns.enabled', 'Advertising campaigns for businesses', 'A price list and who runs the campaigns.'),
        (8, 'plans.enabled', 'Seller plans (suggested)', 'Plan names, prices and what each includes.'),
        (9, 'auth.phone.enabled', 'Create an account and sign in with a phone number', 'Phone sign-in turned on in Supabase with "confirm phone" OFF. Numbers are not confirmed by text until the next switch is on.'),
        (10, 'sms.verification.enabled', 'Confirm phone numbers by text message', 'A text message company chosen and connected to Supabase, and a price per SMS you accept. Keep OFF until then.')
      ) as v(ord, key, label, needs)
      union all
      select 10 + t.o::int, public.region_key(t.p), t.p || ' province',
             'Someone to answer sellers and buyers there, delivery that works there, and its towns checked on the map.'
      from unnest(public.region_provinces()) with ordinality as t(p, o)
    ) k
  );
end;
$$;

create or replace function public.feature_switch_set(p_key text, p_on boolean, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_key is null or not (p_key = any (public.feature_keys())) then
    raise exception 'Unknown switch.' using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this switch.' using errcode = 'check_violation';
  end if;
  -- Never close the last open province.
  if p_key like 'region.%' and not p_on
     and not exists (select 1 from unnest(public.region_provinces()) p
                     where public.region_key(p) <> p_key and public.feature_on(public.region_key(p))) then
    raise exception 'At least one province must stay open.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values (p_key, case when p_on then '1'::jsonb else '0'::jsonb end)
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('feature_switch.set', 'setting', p_key, jsonb_build_object('on', p_on, 'reason', why));
end;
$$;

-- ---------------------------------------------------------------------------
-- Refuse NEW or CHANGED places in a province that is off
-- ---------------------------------------------------------------------------

create function public.enforce_open_province() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  prov text;
begin
  if new.location_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.location_id is not distinct from old.location_id then return new; end if;
  select l.province into prov from public.locations l where l.id = new.location_id;
  if prov is not null and not public.province_open(prov) then
    raise exception 'YOUcart is not open in % province yet. Choose a place in a province that is open.', prov
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;
revoke all on function public.enforce_open_province() from public, anon, authenticated;

create trigger listings_open_province before insert or update of location_id on public.listings
  for each row execute function public.enforce_open_province();
create trigger profiles_open_province before insert or update of location_id on public.profiles
  for each row execute function public.enforce_open_province();
create trigger businesses_open_province before insert or update of location_id on public.businesses
  for each row execute function public.enforce_open_province();
create trigger business_branches_open_province before insert or update of location_id on public.business_branches
  for each row execute function public.enforce_open_province();
create trigger saved_addresses_open_province before insert or update of location_id on public.saved_addresses
  for each row execute function public.enforce_open_province();
