-- Email-only contact verification while SMS is off (0050, 0051).
begin;
create schema zm_test;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null');
  end if;
end $$;

insert into auth.users (id, email, raw_user_meta_data) values
  ('d0000000-0000-0000-0000-000000000001', 'eo1@example.com', '{"display_name":"Eo One"}'),
  ('d0000000-0000-0000-0000-000000000002', 'eo2@example.com', '{"display_name":"Eo Two"}');

select zm_test.expect_equal((select verification_level::text from public.profiles where id = 'd0000000-0000-0000-0000-000000000001'), 'unverified', 'starts unverified');

-- SMS codes are off: confirming the email is enough.
update auth.users set email_confirmed_at = now() where id = 'd0000000-0000-0000-0000-000000000001';
select zm_test.expect_equal((select verification_level::text from public.profiles where id = 'd0000000-0000-0000-0000-000000000001'), 'contact_verified', 'email only, SMS off');

-- SMS codes are on: email alone is not enough, email and phone are.
update public.platform_settings set value = '1'::jsonb where key = 'sms.verification.enabled';
update auth.users set email_confirmed_at = now() where id = 'd0000000-0000-0000-0000-000000000002';
select zm_test.expect_equal((select verification_level::text from public.profiles where id = 'd0000000-0000-0000-0000-000000000002'), 'unverified', 'email only, SMS on');
update auth.users set phone_confirmed_at = now() where id = 'd0000000-0000-0000-0000-000000000002';
select zm_test.expect_equal((select verification_level::text from public.profiles where id = 'd0000000-0000-0000-0000-000000000002'), 'contact_verified', 'email and phone, SMS on');

rollback;
