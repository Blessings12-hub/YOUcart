-- Ordinary signed-in users must not be able to read the internal moderation flag on profiles.
do $$
begin
  if has_column_privilege('authenticated', 'public.profiles', 'always_review', 'SELECT') then
    raise exception 'authenticated can read profiles.always_review';
  end if;
  if has_column_privilege('anon', 'public.profiles', 'always_review', 'SELECT') then
    raise exception 'anon can read profiles.always_review';
  end if;
end $$;
