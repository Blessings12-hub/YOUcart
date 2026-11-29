-- 0041: the platform is now called YOUcart (it was ZedMarket).
--
-- 1. Messages written inside database functions are updated by re-creating each function with the new name.
--    Nothing else about those functions changes: the same code, owner, access rights and settings are kept.
-- 2. The seller agreement is a legal text people accept. Version 1 is never rewritten. A new version 2 with the new name
--    becomes the current one, so the record of what each seller accepted stays true.
-- The internal delivery provider value 'zedmarket' is left as it is: it is a code, not shown to people.

do $$
declare
  f record;
  def text;
begin
  for f in
    select p.oid
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.prokind = 'f'
       and pg_get_functiondef(p.oid) like '%ZedMarket%'
  loop
    def := replace(pg_get_functiondef(f.oid), 'ZedMarket', 'YOUcart');
    execute def;
  end loop;
end
$$;

update public.seller_agreements set is_current = false where is_current;
insert into public.seller_agreements (version, title, body, is_current)
select (select max(version) from public.seller_agreements) + 1,
       replace(title, 'ZedMarket', 'YOUcart'),
       replace(body, 'ZedMarket', 'YOUcart'),
       true
  from public.seller_agreements
 where version = (select max(version) from public.seller_agreements);
