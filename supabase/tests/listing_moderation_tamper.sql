-- Security: a seller must not be able to approve their own listing, or reopen a rejected one, by editing the
-- moderation columns directly. Run against a throwaway database. One transaction, rolled back at the end.
begin;

insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000b1', 'tamper-seller@example.test', '{"display_name":"Tamper Seller"}');
insert into public.locations (province, town, area) values ('Lusaka', 'Lusaka', 'Tamper Area') on conflict do nothing;
update public.platform_settings set value = 'true' where key = 'moderation.review_every_listing';

create schema zm_test;
grant usage on schema zm_test to authenticated;
create function zm_test.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  execute 'set local role authenticated';
end $$;

-- An active listing waiting for a moderator (created as the system, like the publish flow does).
insert into public.listings (id, seller_id, category_id, location_id, title, description, price_zmw, condition, status)
select '20000000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000b1', c.id, l.id,
       'Tamper phone', 'A plain, harmless item', 100, 'new', 'draft'
  from public.categories c, public.locations l where c.slug = 'electronics' and l.area = 'Tamper Area';
insert into public.listing_images (listing_id, storage_path, position)
values ('20000000-0000-0000-0000-000000000001', 'x/t.jpg', 0);
update public.listings set status = 'active' where id = '20000000-0000-0000-0000-000000000001';
do $$ begin
  if (select moderation_status::text from public.listings where id = '20000000-0000-0000-0000-000000000001') <> 'pending' then
    raise exception 'Setup: listing should be waiting for a moderator';
  end if;
end $$;

-- The rights themselves: signed-in users may only write the ordinary listing columns, never the review columns.
do $$
declare bad text;
begin
  select string_agg(distinct privilege_type || ' ' || coalesce(column_name, 'table'), ', ') into bad
    from (
      select privilege_type, null::text as column_name from information_schema.table_privileges
       where table_schema = 'public' and table_name = 'listings' and grantee in ('authenticated', 'anon', 'PUBLIC')
         and privilege_type in ('INSERT', 'UPDATE')
      union all
      select privilege_type, column_name from information_schema.column_privileges
       where table_schema = 'public' and table_name = 'listings' and grantee in ('authenticated', 'anon', 'PUBLIC')
         and privilege_type in ('INSERT', 'UPDATE')
         and column_name in ('moderation_status', 'moderation_note', 'moderation_reason_code', 'review_kind', 'review_path', 'seller_id', 'sold_at', 'text_fingerprint')
    ) x;
  if bad is not null then raise exception 'SECURITY: users can write review columns of listings (%)', bad; end if;
end $$;

-- The seller tries to approve it themselves.
select zm_test.act_as('00000000-0000-0000-0000-0000000000b1');
do $$ begin
  begin
    update public.listings set moderation_status = 'approved' where id = '20000000-0000-0000-0000-000000000001';
  exception when others then null;
  end;
  if (select moderation_status::text from public.listings where id = '20000000-0000-0000-0000-000000000001') <> 'pending' then
    raise exception 'SECURITY: a seller approved their own listing';
  end if;
end $$;

-- ...or clear a moderator's rejection note / reason.
do $$ begin
  begin
    update public.listings set moderation_status = 'approved', moderation_note = 'ok', review_path = 'auto_trusted'
     where id = '20000000-0000-0000-0000-000000000001';
  exception when others then null;
  end;
  if (select moderation_status::text from public.listings where id = '20000000-0000-0000-0000-000000000001') <> 'pending' then
    raise exception 'SECURITY: a seller approved their own listing (with review_path)';
  end if;
end $$;

rollback;
