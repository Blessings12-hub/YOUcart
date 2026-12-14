-- 0086: search stays fast with a big catalogue.
-- Before: with 100,000 live listings the first page of search took about 3.6 seconds, because the sort was written as one
-- expression that no index could serve, so every listing was sorted first. Now each sort order is its own query and each
-- has a matching index, so the first page reads about 20 rows (a few milliseconds).

create index if not exists listings_live_new_idx on public.listings (created_at desc, id)
  where status = 'active' and moderation_status = 'approved';
create index if not exists listings_live_price_asc_idx on public.listings (price_zmw, created_at desc, id)
  where status = 'active' and moderation_status = 'approved';
create index if not exists listings_live_price_desc_idx on public.listings (price_zmw desc, created_at desc, id)
  where status = 'active' and moderation_status = 'approved';

create or replace function public.search_listings(
  p_term text default null, p_category_id integer default null, p_location_id integer default null, p_town text default null,
  p_conditions public.item_condition[] default '{}', p_min_price numeric default null, p_max_price numeric default null,
  p_verified_only boolean default false, p_sort text default 'newest', p_limit integer default 20, p_offset integer default 0,
  p_seller_id uuid default null)
returns setof public.public_listings
language plpgsql stable security definer set search_path = '' as $$
declare
  t text := nullif(btrim(p_term), '');
  pat text := case when nullif(btrim(p_term), '') is null then null
                   else '%' || replace(replace(replace(btrim(p_term), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
  lim integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  off integer := greatest(coalesce(p_offset, 0), 0);
begin
  if p_sort = 'price_asc' then
    return query
      select pl.* from public.public_listings pl
       where (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_town is null or pl.town = p_town) and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.price_zmw asc, pl.created_at desc, pl.id limit lim offset off;
  elsif p_sort = 'price_desc' then
    return query
      select pl.* from public.public_listings pl
       where (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_town is null or pl.town = p_town) and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.price_zmw desc, pl.created_at desc, pl.id limit lim offset off;
  else
    return query
      select pl.* from public.public_listings pl
       where (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_town is null or pl.town = p_town) and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.created_at desc, pl.id limit lim offset off;
  end if;
end $$;

create or replace function public.search_listings_in_province(
  p_province text, p_term text default null, p_category_id integer default null, p_location_id integer default null,
  p_conditions public.item_condition[] default '{}', p_min_price numeric default null, p_max_price numeric default null,
  p_verified_only boolean default false, p_sort text default 'newest', p_limit integer default 20, p_offset integer default 0,
  p_seller_id uuid default null)
returns setof public.public_listings
language plpgsql stable security definer set search_path = '' as $$
declare
  t text := nullif(btrim(p_term), '');
  pat text := case when nullif(btrim(p_term), '') is null then null
                   else '%' || replace(replace(replace(btrim(p_term), '\', '\\'), '%', '\%'), '_', '\_') || '%' end;
  lim integer := least(greatest(coalesce(p_limit, 20), 1), 50);
  off integer := greatest(coalesce(p_offset, 0), 0);
begin
  if p_sort = 'price_asc' then
    return query
      select pl.* from public.public_listings pl join public.locations loc on loc.id = pl.location_id
       where loc.province = p_province
         and (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.price_zmw asc, pl.created_at desc, pl.id limit lim offset off;
  elsif p_sort = 'price_desc' then
    return query
      select pl.* from public.public_listings pl join public.locations loc on loc.id = pl.location_id
       where loc.province = p_province
         and (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.price_zmw desc, pl.created_at desc, pl.id limit lim offset off;
  else
    return query
      select pl.* from public.public_listings pl join public.locations loc on loc.id = pl.location_id
       where loc.province = p_province
         and (t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))
         and (p_category_id is null or pl.category_id = p_category_id) and (p_location_id is null or pl.location_id = p_location_id)
         and (p_seller_id is null or pl.seller_id = p_seller_id)
         and (cardinality(coalesce(p_conditions, '{}')) = 0 or pl.condition = any (p_conditions))
         and (p_min_price is null or pl.price_zmw >= p_min_price) and (p_max_price is null or pl.price_zmw <= p_max_price)
         and (not coalesce(p_verified_only, false) or pl.seller_level <> 'unverified')
       order by pl.created_at desc, pl.id limit lim offset off;
  end if;
end $$;
