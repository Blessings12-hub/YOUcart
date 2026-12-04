-- Migration 0053: with the switch on, a new listing waits for a moderator; with it off, only flagged listings wait.
-- Run against a throwaway database, never production. One transaction, rolled back at the end.
begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'rev-seller@example.test', '{"display_name":"Review Seller"}');
insert into public.locations (province, town, area) values ('Lusaka', 'Lusaka', 'Review Area') on conflict do nothing;

create function pg_temp.post(p_title text) returns text
language plpgsql as $$
declare new_id uuid;
begin
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status)
  select '00000000-0000-0000-0000-0000000000a1', c.id, l.id, p_title, 'A plain, harmless item', 100, 'new', 'draft'
    from public.categories c, public.locations l
   where c.slug = 'electronics' and l.area = 'Review Area'
  returning id into new_id;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  return (select moderation_status::text from public.listings where id = new_id);
end $$;

-- (The test runner switches the setting off before the older tests, so the default is not checked here;
-- the migration inserts it as 'true'.)

-- Switch on: a plain listing waits.
update public.platform_settings set value = 'true' where key = 'moderation.review_every_listing';
do $$
begin
  if pg_temp.post('Plain phone one') <> 'pending' then
    raise exception 'With the switch on, a new listing must wait for a moderator';
  end if;
end $$;

-- Switch off: a plain listing from an established-looking rule set is approved by the rules, as before.
update public.platform_settings set value = 'false' where key = 'moderation.review_every_listing';
do $$
begin
  if pg_temp.post('Plain phone two') <> 'approved' then
    raise exception 'With the switch off, an unflagged listing should be approved by the rules';
  end if;
end $$;

-- A draft (for example a copy of a sold listing) must not sit as "pending": nobody can review it in the queue.
update public.platform_settings set value = 'true' where key = 'moderation.review_every_listing';
do $$
declare new_id uuid; st text;
begin
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status)
  select '00000000-0000-0000-0000-0000000000a1', c.id, l.id, 'Draft copy one', 'A plain, harmless item', 100, 'new', 'draft'
    from public.categories c, public.locations l where c.slug = 'electronics' and l.area = 'Review Area'
  returning id into new_id;
  select moderation_status::text into st from public.listings where id = new_id;
  if st = 'pending' then raise exception 'A draft must not be pending'; end if;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  if (select moderation_status::text from public.listings where id = new_id) <> 'pending' then
    raise exception 'Publishing a draft must send it to the moderation queue';
  end if;
end $$;

rollback;
