-- 0046: a switch for signing in with a phone number and an SMS code. OFF by default.
-- The switch only decides whether the app SHOWS the phone option. Sending real SMS also needs an SMS company set up in
-- Supabase (Authentication, then Sign In / Providers, then Phone). Until you do that, leave this off.

insert into public.platform_settings (key, value, note) values
  ('auth.phone.enabled', '0', 'Show "Use my phone number" sign-in. Turn on only after an SMS provider is set up in Supabase and a price per SMS is accepted.')
on conflict (key) do nothing;

create or replace function public.feature_keys() returns text[]
language sql immutable set search_path = ''
as $$ select array['payments.enabled', 'delivery.live_tracking.enabled', 'delivery.partner.enabled', 'fees.commission.enabled',
                   'fees.buyer_service.enabled', 'promotion.enabled', 'ads.campaigns.enabled', 'plans.enabled', 'auth.phone.enabled'] $$;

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
      (9, 'auth.phone.enabled', 'Sign in with phone number (SMS code)', 'An SMS company set up in Supabase, a price per SMS you accept, and CAPTCHA plus rate limits on.')
    ) as k(ord, key, label, needs)
  );
end;
$$;
