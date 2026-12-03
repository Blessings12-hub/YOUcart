-- Migration 0058: deliveries can only use YOUcart's own delivery.
begin;
do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'deliveries_own_delivery_only' and conrelid = 'public.deliveries'::regclass) then
    raise exception 'FAIL: the own-delivery-only rule is missing';
  end if;
  if (select pg_get_constraintdef(oid) from pg_constraint where conname = 'deliveries_own_delivery_only') not like '%zedmarket%' then
    raise exception 'FAIL: the rule does not name the own delivery provider';
  end if;
  raise notice 'PASS: only own delivery is accepted';
end $$;
rollback;
