-- Migration 0041: the platform name change.
--
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/youcart_name.sql
begin;
do $$
begin
  -- Version 1 of the seller agreement is kept exactly as people may have accepted it.
  if not exists (select 1 from public.seller_agreements where version = 1 and not is_current and body like '%ZedMarket%') then
    raise exception 'FAIL: version 1 of the seller agreement was changed or is still current';
  end if;
  -- Version 2 carries the new name; version 3 (migration 0056) is the rewritten YOUcart agreement and the only current one.
  if (select count(*) from public.seller_agreements where is_current) <> 1 then
    raise exception 'FAIL: there must be exactly one current seller agreement';
  end if;
  if not exists (select 1 from public.seller_agreements where version = 2 and not is_current and body like '%YOUcart%' and body not like '%ZedMarket%') then
    raise exception 'FAIL: version 2 should be kept and use the new name';
  end if;
  if not exists (select 1 from public.seller_agreements where version = 3 and is_current and body like '%YOUcart%' and body not like '%ZedMarket%' and body not like '%DRAFT%') then
    raise exception 'FAIL: version 3 should be current, in YOUcart wording';
  end if;
  -- No function still shows the old name to people.
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'public' and p.prokind = 'f' and pg_get_functiondef(p.oid) like '%ZedMarket%') then
    raise exception 'FAIL: a function still contains the old name';
  end if;
  raise notice 'PASS: YOUcart name change checks';
end
$$;
rollback;
