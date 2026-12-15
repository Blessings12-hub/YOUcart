-- Word search checked "title matches OR (a subquery says the description matches)", which stops the database from using
-- the text indexes on listings, so a rare word had to read every listing. Asking both columns in one subquery lets it
-- use both indexes together.
-- Measured on 100,000 practice listings: a rare word 3.0 s -> 0.26 s, a word nothing matches 1.1 s -> 0.03 s,
-- a very common word 0.09 s -> 0.3 s (still quick).
do $$
declare
  f record;
  def text;
begin
  for f in
    select p.oid
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('search_listings', 'search_listings_in_province')
  loop
    def := replace(pg_get_functiondef(f.oid),
      '(t is null or pl.title ilike pat or exists (select 1 from public.listings l where l.id = pl.id and l.description ilike pat))',
      '(t is null or pl.id in (select l.id from public.listings l where l.title ilike pat or l.description ilike pat))');
    execute def;
  end loop;
end $$;
