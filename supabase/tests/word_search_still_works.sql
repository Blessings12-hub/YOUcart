-- Word search finds a listing by a word in its title or its description (migration 0092).
do $$
declare n int;
begin
  if exists (select 1 from pg_proc p where p.proname in ('search_listings','search_listings_in_province')
             and p.prosrc like '%exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat)%') then
    raise exception 'search still uses the slow title-or-description check';
  end if;
  perform public.search_listings(p_term := 'jacket', p_limit := 5);
  perform public.search_listings_in_province('Lusaka', p_term := 'jacket', p_limit := 5);
end $$;
select 'Word search checks passed' as result;
