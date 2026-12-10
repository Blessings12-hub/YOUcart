-- Clean-ups from the security and speed audit. Nothing here changes what anyone is allowed to do.

-- 1. One staff write policy per action instead of "ALL", so reading categories and places only checks one read policy.
drop policy if exists categories_staff_write on public.categories;
create policy categories_staff_insert on public.categories for insert to authenticated
  with check (public.has_staff_role('moderator') or public.has_staff_role('tech_admin'));
create policy categories_staff_update on public.categories for update to authenticated
  using (public.has_staff_role('moderator') or public.has_staff_role('tech_admin'))
  with check (public.has_staff_role('moderator') or public.has_staff_role('tech_admin'));
create policy categories_staff_delete on public.categories for delete to authenticated
  using (public.has_staff_role('moderator') or public.has_staff_role('tech_admin'));

drop policy if exists locations_tech_admin on public.locations;
create policy locations_tech_insert on public.locations for insert to authenticated
  with check (public.has_staff_role('tech_admin'));
create policy locations_tech_update on public.locations for update to authenticated
  using (public.has_staff_role('tech_admin')) with check (public.has_staff_role('tech_admin'));
create policy locations_tech_delete on public.locations for delete to authenticated
  using (public.has_staff_role('tech_admin'));

-- 2. listing_reservations has the same unique index twice (the primary key and a separate unique rule).
do $$
begin
  alter table public.listing_reservations drop constraint if exists listing_reservations_order_id_key;
exception when others then
  raise notice 'Kept listing_reservations_order_id_key: %', sqlerrm;
end $$;

-- 3. Give every foreign key in the public schema an index that starts with its columns.
-- Deleting or changing a parent row (a user, a listing) otherwise scans the whole child table.
do $$
declare
  r record;
  idx text;
begin
  for r in
    select c.conrelid, c.conname, c.conkey, t.relname as tbl,
           (select string_agg(quote_ident(a.attname), ', ' order by k.ord)
              from unnest(c.conkey) with ordinality k(attnum, ord)
              join pg_attribute a on a.attrelid = c.conrelid and a.attnum = k.attnum) as cols
      from pg_constraint c
      join pg_class t on t.oid = c.conrelid
      join pg_namespace n on n.oid = t.relnamespace
     where c.contype = 'f' and n.nspname = 'public' and t.relkind = 'r'
       and not exists (
         select 1 from pg_index i
          where i.indrelid = c.conrelid and i.indisvalid
            and (i.indkey::int2[])[0:array_length(c.conkey, 1) - 1] = c.conkey)
  loop
    idx := left(r.tbl || '_' || regexp_replace(r.conname, '^.*_(.*)_fkey$', '\1') || '_fk_idx', 63);
    execute format('create index if not exists %I on public.%I (%s)', idx, r.tbl, r.cols);
  end loop;
end $$;
