-- 0067: put back public.sms_sending_allowed().
-- Migration 0052 dropped it while no text message company was chosen. The send-sms Edge Function (Ontech BulkSMS) asks it before every
-- text, so without it every request failed with PGRST202 and the person saw "Failed to reach hook". Only the service role (the Edge
-- Function) may ask. It is true only while the staff switch "Confirm phone numbers by text message" is ON, so a direct call to
-- Supabase Auth cannot spend credits while the switch is off.
create or replace function public.sms_sending_allowed() returns boolean
language sql stable security definer set search_path = ''
as $$ select public.feature_on('sms.verification.enabled') $$;
revoke all on function public.sms_sending_allowed() from public, anon, authenticated;
grant execute on function public.sms_sending_allowed() to service_role;
