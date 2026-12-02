-- 0052: phone-number accounts WITHOUT text-message confirmation, for now.
-- No SMS company is chosen yet, so nothing here sends a text. The "SMS verification" switch (0051) stays, with provider-neutral
-- wording: when a company is chosen and connected it turns on confirming numbers.
-- "auth.phone.enabled" now means: people can create an account and sign in with a phone number and a password.

drop function if exists public.sms_sending_allowed();

update public.platform_settings
   set note = 'Confirm phone numbers by text message. Turn on only after a text message company is chosen, connected to Supabase, and a price per SMS is accepted.'
 where key = 'sms.verification.enabled';
update public.platform_settings
   set note = 'Allow creating an account and signing in with a phone number and password. Numbers are NOT confirmed by text until the SMS switch is on.'
 where key = 'auth.phone.enabled';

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
      (9, 'auth.phone.enabled', 'Create an account and sign in with a phone number', 'Phone sign-in turned on in Supabase with "confirm phone" OFF. Numbers are not confirmed by text until the next switch is on.'),
      (10, 'sms.verification.enabled', 'Confirm phone numbers by text message', 'A text message company chosen and connected to Supabase, and a price per SMS you accept. Keep OFF until then.')
    ) as k(ord, key, label, needs)
  );
end;
$$;
