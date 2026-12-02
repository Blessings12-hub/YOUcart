-- Contact verification without SMS (0050).
-- Until an SMS provider is chosen (switch "auth.phone.enabled" stays off) nobody can confirm a phone number, so
-- requiring both made "Become a seller" impossible. While that switch is off, a confirmed email is enough for
-- 'contact_verified'. When SMS is switched on, both are required again for new confirmations.
create or replace function public.sync_contact_verification()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if new.email_confirmed_at is not null
     and (new.phone_confirmed_at is not null or not public.feature_on('auth.phone.enabled')) then
    update public.profiles
       set verification_level = 'contact_verified'
     where id = new.id and verification_level = 'unverified';
  end if;
  return new;
end;
$$;

-- People who already confirmed their email while SMS was off.
update public.profiles p
   set verification_level = 'contact_verified'
  from auth.users u
 where u.id = p.id
   and p.verification_level = 'unverified'
   and u.email_confirmed_at is not null
   and not public.feature_on('auth.phone.enabled');
