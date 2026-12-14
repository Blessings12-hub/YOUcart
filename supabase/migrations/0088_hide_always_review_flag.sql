-- Any signed-in user could read other people's internal "always review" moderation flag.
-- Staff and the app read it through functions, never straight from the table.
revoke select (always_review) on public.profiles from authenticated, anon, public;
