-- 0088 had no effect because signed-in users held a table-wide select grant on profiles.
-- Replace it with a column list that leaves out the internal "always review" moderation flag.
revoke select on public.profiles from authenticated, anon, public;
grant select (id, display_name, bio, avatar_path, location_id, verification_level, account_state,
              created_at, updated_at, seller_status, deleted_at, terms_version, terms_accepted_at)
  on public.profiles to authenticated;
