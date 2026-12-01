-- 0048: the database knows whether it is the LIVE one or a TEST one.
-- The app asks once when it starts. A test copy of the app that ends up talking to the live database (or the other way round)
-- shows a stop screen instead of touching any data. Every new database says 'live' until someone sets it to 'test'
-- (the test project is set to 'test' once, see docs/ENVIRONMENTS.md). Failing safe: a test app on a database that
-- wrongly says 'live' is blocked, never allowed.

insert into public.platform_settings (key, value, note) values
  ('app.environment', '"live"'::jsonb, 'live or test. Only the YOUcart-test project is set to test. The app refuses to mix them.')
on conflict (key) do nothing;

create function public.app_environment() returns text
language sql stable security definer set search_path = ''
as $$
  select coalesce((select s.value #>> '{}' from public.platform_settings s where s.key = 'app.environment'), 'live')
$$;

revoke all on function public.app_environment() from public, anon, authenticated;
grant execute on function public.app_environment() to anon, authenticated;
