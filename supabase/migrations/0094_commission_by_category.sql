-- Commission by category. A category can have its own percent; anything without one (and whose parent has none) pays the
-- flat percent in settings ("fees.commission.percent", 4 today). The rate is picked when the order is confirmed or the chat
-- sale is marked sold, and an order keeps the rate it was quoted even if the table changes later.
create table public.commission_rates (
  category_id integer primary key references public.categories (id) on delete cascade,
  percent numeric(4, 2) not null check (percent >= 0 and percent <= 10),
  note text check (note is null or char_length(note) <= 300),
  updated_by uuid references public.profiles (id) on delete set null,
  updated_at timestamptz not null default now()
);
alter table public.commission_rates enable row level security;
-- No grants: read and changed only through the functions below.

-- The rate for one listing's category, or its parent's; null means "use the flat percent".
create function public.commission_percent_for(p_listing uuid)
returns numeric
language sql stable security definer set search_path = ''
as $$
  select r.percent
    from public.listings l
    join public.categories c on c.id = l.category_id
    join public.commission_rates r on r.category_id in (c.id, c.parent_id)
   where l.id = p_listing
   order by (r.category_id = c.id) desc
   limit 1
$$;

create function public.commission_rates_list()
returns table (category_id integer, category text, percent numeric, note text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('finance')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return query
    select r.category_id, c.name::text, r.percent, r.note
      from public.commission_rates r join public.categories c on c.id = r.category_id
     order by c.name;
end;
$$;

-- percent null removes the category's own rate (it goes back to the flat percent).
create function public.commission_rate_set(p_category integer, p_percent numeric, p_reason text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if not exists (select 1 from public.categories c where c.id = p_category) then
    raise exception 'Choose a category.' using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this.' using errcode = 'check_violation';
  end if;
  if p_percent is null then
    delete from public.commission_rates where category_id = p_category;
  else
    if p_percent < 0 or p_percent > 10 then
      raise exception 'Enter a number from 0 to 10.' using errcode = 'check_violation';
    end if;
    insert into public.commission_rates (category_id, percent, note, updated_by)
    values (p_category, round(p_percent, 2), why, (select auth.uid()))
    on conflict (category_id) do update
      set percent = excluded.percent, note = excluded.note, updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform public.write_audit('commission_rate.set', 'category', p_category::text,
    jsonb_build_object('percent', p_percent, 'reason', why));
end;
$$;

-- fee_amounts gets an optional listing, so the quote and the ledger use the category rate.
create function public.fee_amounts(p_item numeric, p_commission_on boolean, p_buyer_fee_on boolean, p_listing uuid)
returns table (commission_pct numeric, commission_zmw numeric, buyer_fee_zmw numeric)
language plpgsql stable security definer set search_path = ''
as $$
declare
  pct numeric := coalesce(public.commission_percent_for(p_listing), public.setting_numeric('fees.commission.percent', 4));
  bpct numeric := public.setting_numeric('fees.buyer_service.percent', 2);
  bmin numeric := public.setting_numeric('fees.buyer_service.min_zmw', 0);
  bmax numeric := public.setting_numeric('fees.buyer_service.max_zmw', 50);
begin
  commission_pct := case when p_commission_on then pct else 0 end;
  commission_zmw := case when p_commission_on then round(p_item * pct / 100, 2) else 0 end;
  buyer_fee_zmw := case when p_buyer_fee_on and p_item > 0
                        then round(least(greatest(p_item * bpct / 100, bmin), greatest(bmax, bmin)), 2) else 0 end;
  return next;
end;
$$;

-- Point the order snapshot, the order quote and the chat-sale charge at the category rate.
do $$
declare
  f record;
  def text;
begin
  for f in
    select p.oid, p.proname
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and p.proname in ('orders_fee_snapshot', 'order_fee_quote', 'listing_sold_commission')
  loop
    def := pg_get_functiondef(f.oid);
    def := replace(def, 'public.fee_amounts(new.item_price_zmw, c, b)', 'public.fee_amounts(new.item_price_zmw, c, b, new.listing_id)');
    def := replace(def, 'public.fee_amounts(o.item_price_zmw, c, b)', 'public.fee_amounts(o.item_price_zmw, c, b, o.listing_id)');
    def := replace(def, 'pct numeric := public.setting_numeric(''fees.commission.percent'', 4);',
                        'pct numeric := coalesce(public.commission_percent_for(new.id), public.setting_numeric(''fees.commission.percent'', 4));');
    execute def;
  end loop;
end $$;

revoke execute on function public.commission_percent_for(uuid), public.commission_rates_list(),
  public.commission_rate_set(integer, numeric, text), public.fee_amounts(numeric, boolean, boolean, uuid)
  from public, anon, authenticated;
grant execute on function public.commission_rates_list(), public.commission_rate_set(integer, numeric, text) to authenticated;
