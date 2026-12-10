-- Second pass for foreign key indexes. Migration 0072 named each index after the last word of the
-- constraint name, so two keys on one table (for example requested_by and approved_by) could collide
-- and the second index was skipped. This names each index after the whole constraint, and ignores
-- partial indexes when deciding whether a key is already covered.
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
          where i.indrelid = c.conrelid and i.indisvalid and i.indpred is null
            and (i.indkey::int2[])[0:array_length(c.conkey, 1) - 1] = c.conkey)
  loop
    idx := left(regexp_replace(r.conname, '_fkey$', '') || '_idx', 63);
    execute format('create index if not exists %I on public.%I (%s)', idx, r.tbl, r.cols);
  end loop;
end $$;
