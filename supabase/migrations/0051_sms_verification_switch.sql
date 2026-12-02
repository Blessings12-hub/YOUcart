-- 0051: one master switch for text messages (SMS) with verification codes. OFF by default.
--
-- While it is OFF: no text is ever sent, so no SMS credits are used. A phone number can still be saved privately
-- (0047) but it is not verified, and a confirmed email is enough to count as contact verified (0050).
-- While it is ON: the "send-sms" Edge Function may send codes through Ontech BulkSMS, people can verify their number
-- inside the app, and a verified phone AND a confirmed email are required again for contact verification.
-- "auth.phone.enabled" (0046) still decides whether the "Use my phone number" sign-in is shown, and it works
-- only for accounts that already have a verified number.

insert into public.platform_settings (key, value, note) values
  ('sms.verification.enabled', '0', 'Send SMS verification codes through Ontech BulkSMS. Turn on only after the Ontech secrets and the Supabase Send SMS hook are set up (docs/SMS_SETUP.md). Every code costs SMS credit.')
on conflict (key) do nothing;

create or replace function public.feature_keys() returns text[]
language sql immutable set search_path = ''
as $$ select array['payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
                   'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled', 'auth.phone.enabled',
                   'sms.verification.enabled'] $$;

create or replace function public.feature_switches_status() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return (
    select jsonb_agg(jsonb_build_object('key', k.key, 'on', public.feature_on(k.key), 'label', k.label, 'needs', k.needs) order by k.ord)
    from (values
      (1, 'payments.enabled', 'Mobile money payments (MTN / Airtel)', 'A mobile money provider account and its technical details, plus legal review.'),
      (2, 'delivery.live_tracking.enabled', 'Live delivery tracking', 'A rider app or delivery partner that sends locations.'),
      (3, 'delivery.partner.enabled', 'Delivery partner', 'The partner''s name, how they report status, and their fees.'),
      (4, 'fees.commission.enabled', 'Seller commission', 'The percentage (planned 3 to 5), and how it is collected from sellers.'),
      (5, 'fees.buyer_service.enabled', 'Buyer service fee', 'The amount, and advice on how it must be described and taxed.'),
      (6, 'promotion.enabled', 'Paid listing promotion', 'The price per period.'),
      (7, 'ads.campaigns.enabled', 'Advertising campaigns for businesses', 'A price list and who runs the campaigns.'),
      (8, 'plans.enabled', 'Seller plans (suggested)', 'Plan names, prices and what each includes.'),
      (9, 'auth.phone.enabled', 'Sign in with phone number (SMS code)', 'SMS verification codes switched on below, and the person''s number already verified. It never creates new accounts.'),
      (10, 'sms.verification.enabled', 'SMS verification codes (Ontech BulkSMS)', 'The Ontech secrets and the Supabase Send SMS hook set up (docs/SMS_SETUP.md). Each code uses paid credit, so keep this OFF except when testing.')
    ) as k(ord, key, label, needs)
  );
end;
$$;

-- The send-sms Edge Function asks this before it calls Ontech, so even a direct call to Supabase Auth cannot spend credits
-- while the switch is off. Only the service role (the Edge Function) may ask.
create function public.sms_sending_allowed() returns boolean
language sql stable security definer set search_path = ''
as $$ select public.feature_on('sms.verification.enabled') $$;
revoke all on function public.sms_sending_allowed() from public, anon, authenticated;
grant execute on function public.sms_sending_allowed() to service_role;

-- Contact verification: email alone is enough while SMS codes are off; with them on, email and phone are both needed.
create or replace function public.sync_contact_verification()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.email_confirmed_at is not null
     and (new.phone_confirmed_at is not null or not public.feature_on('sms.verification.enabled')) then
    update public.profiles
       set verification_level = 'contact_verified'
     where id = new.id and verification_level = 'unverified';
  end if;
  return new;
end;
$$;
