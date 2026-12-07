-- 0068: what a seller owes YOUcart, a limit on unpaid fees, and one-off charges that staff can add.
--
-- Buyers pay sellers directly, so YOUcart never sees the money. Fees are recorded in the ledger (migration 0042) and the
-- seller pays them to YOUcart by hand; finance marks them collected with the payment reference.
--
--   * my_fees() now also says whether the seller is blocked, the limit, and how to pay (text set by the tech admin).
--   * Two settings, both 0 = OFF: an unpaid-fees limit in kwacha, and the number of days a fee may stay unpaid.
--     When either is passed, the seller cannot PUBLISH new listings until they pay. Existing listings stay live.
--   * Finance can add a one-off charge (verification fee, shop page fee) by ID number. It lands in the same ledger.
--
-- Not decided here: the limit, the days, the prices, and how fees must be described and taxed (owner + accountant).

insert into public.platform_settings (key, value, note) values
  ('fees.debt_limit.zmw', '0', 'Sellers who owe YOUcart this much or more cannot publish new listings until they pay. 0 = no limit.'),
  ('fees.debt_overdue_days', '0', 'Sellers with a fee unpaid for this many days cannot publish new listings until they pay. 0 = no limit.'),
  ('fees.pay_instructions', '""', 'Plain words shown to sellers on My fees: how to pay YOUcart. Set by the tech admin.')
on conflict (key) do nothing;

-- The ledger may now hold two more kinds of one-off charge.
alter table public.ledger_entries drop constraint ledger_entries_kind_check;
alter table public.ledger_entries add constraint ledger_entries_kind_check
  check (kind in ('commission', 'buyer_fee', 'promotion', 'campaign', 'plan', 'verification', 'storefront'));

-- ---------------------------------------------------------------------------
-- Settings the tech admin may change (same function as before, with the two new limits added)
-- ---------------------------------------------------------------------------

create or replace function public.fee_setting_set(p_key text, p_value numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  maxv numeric;
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  maxv := case p_key
    when 'fees.commission.percent' then 10
    when 'fees.buyer_service.percent' then 15
    when 'fees.buyer_service.min_zmw' then 1000
    when 'fees.buyer_service.max_zmw' then 1000
    when 'promotion.price_zmw_7_days' then 10000
    when 'fees.debt_limit.zmw' then 100000
    when 'fees.debt_overdue_days' then 365
    else null end;
  if maxv is null then
    raise exception 'That setting cannot be changed here.' using errcode = 'check_violation';
  end if;
  if p_value is null or p_value < 0 or p_value > maxv then
    raise exception 'Enter a number from 0 to %.', maxv using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values (p_key, to_jsonb(p_value))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('fee_setting.set', 'setting', p_key, jsonb_build_object('value', p_value, 'reason', why));
end;
$$;

create function public.fee_pay_instructions_set(p_text text, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  body text := left(btrim(coalesce(p_text, '')), 400);
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values ('fees.pay_instructions', to_jsonb(body))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('fee_setting.set', 'setting', 'fees.pay_instructions', jsonb_build_object('reason', why));
end;
$$;

-- ---------------------------------------------------------------------------
-- Is this seller over the limit? (one place, used by the listing gate and by My fees)
-- ---------------------------------------------------------------------------

create function public.fee_debt_state(p_user uuid)
returns table (owed_zmw numeric, oldest_days integer, limit_zmw numeric, overdue_days numeric, blocked boolean)
language plpgsql stable security definer set search_path = ''
as $$
declare
  lim numeric := public.setting_numeric('fees.debt_limit.zmw', 0);
  dys numeric := public.setting_numeric('fees.debt_overdue_days', 0);
begin
  select coalesce(sum(e.amount_zmw), 0),
         coalesce(floor(extract(epoch from (now() - min(e.created_at))) / 86400)::integer, 0)
    into owed_zmw, oldest_days
    from public.ledger_entries e
   where e.user_id = p_user and e.status = 'accrued';
  limit_zmw := lim;
  overdue_days := dys;
  blocked := (lim > 0 and owed_zmw >= lim) or (dys > 0 and owed_zmw > 0 and oldest_days >= dys);
  return next;
end;
$$;

-- Publishing is refused while the seller is over the limit. Drafts, edits and pausing still work.
create function public.listings_fee_gate() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  publishing boolean;
  st record;
begin
  if tg_op = 'INSERT' then
    publishing := new.status = 'active';
  else
    publishing := new.status = 'active' and old.status is distinct from 'active';
  end if;
  if not publishing then return new; end if;
  select * into st from public.fee_debt_state(new.seller_id);
  if st.blocked then
    raise exception 'You owe YOUcart K% in fees. Please pay it before you post new listings. Open Selling and business, then My fees, to see how.', st.owed_zmw::numeric(12, 2)
      using errcode = 'check_violation';
  end if;
  return new;
end;
$$;

create trigger listings_fee_gate before insert or update of status on public.listings
  for each row execute function public.listings_fee_gate();

-- ---------------------------------------------------------------------------
-- What the seller sees (same keys as before, plus the new ones)
-- ---------------------------------------------------------------------------

create or replace function public.my_fees() returns jsonb
language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'owed_zmw', coalesce(sum(amount_zmw) filter (where status = 'accrued'), 0),
    'paid_zmw', coalesce(sum(amount_zmw) filter (where status = 'collected'), 0),
    'blocked', (select s.blocked from public.fee_debt_state((select auth.uid())) s),
    'limit_zmw', (select s.limit_zmw from public.fee_debt_state((select auth.uid())) s),
    'overdue_days', (select s.overdue_days from public.fee_debt_state((select auth.uid())) s),
    'oldest_days', (select s.oldest_days from public.fee_debt_state((select auth.uid())) s),
    'pay_instructions', coalesce((select ps.value #>> '{}' from public.platform_settings ps where ps.key = 'fees.pay_instructions'), ''),
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'amount_zmw', e.amount_zmw, 'status', e.status,
                'order_id', e.order_id, 'note', e.note, 'created_at', e.created_at) order by e.created_at desc)
                from (select * from public.ledger_entries where user_id = (select auth.uid()) order by created_at desc limit 200) e), '[]'))
    from public.ledger_entries where user_id = (select auth.uid())
$$;

-- ---------------------------------------------------------------------------
-- Finance: add a one-off charge by ID number
-- ---------------------------------------------------------------------------

create function public.finance_ledger_charge(p_code text, p_kind text, p_amount numeric, p_note text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  norm text := public.member_code_normalise(p_code);
  who uuid;
  nt text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
  new_id uuid;
begin
  if not public.has_staff_role('finance') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_kind not in ('verification', 'storefront') then
    raise exception 'Choose verification or shop page.' using errcode = 'check_violation';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 10000 then
    raise exception 'Enter an amount from 1 to 10000 kwacha.' using errcode = 'check_violation';
  end if;
  if nt is null or char_length(nt) < 5 then
    raise exception 'Say what the charge is for.' using errcode = 'check_violation';
  end if;
  if norm is null or (norm not like 'USR-%' and norm not like 'SLR-%') then
    raise exception 'Type the seller''s USR or SLR number.' using errcode = 'check_violation';
  end if;
  select m.subject_id into who from public.member_ids m where m.code = norm and m.kind in ('user', 'seller');
  if who is null or not exists (select 1 from public.profiles p where p.id = who) then
    raise exception 'No one has that number.' using errcode = 'no_data_found';
  end if;
  if who = uid then
    raise exception 'You cannot charge yourself.' using errcode = 'insufficient_privilege';
  end if;
  insert into public.ledger_entries (kind, user_id, amount_zmw, note)
  values (p_kind, who, round(p_amount, 2), nt) returning id into new_id;
  perform public.write_audit('ledger.charge', 'ledger_entry', new_id::text,
    jsonb_build_object('kind', p_kind, 'amount_zmw', round(p_amount, 2), 'code', norm, 'note', nt));
  return new_id;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------

revoke execute on function public.fee_setting_set(text, numeric, text), public.fee_pay_instructions_set(text, text),
  public.fee_debt_state(uuid), public.listings_fee_gate(), public.my_fees(), public.finance_ledger_charge(text, text, numeric, text)
  from public, anon, authenticated;
grant execute on function public.fee_setting_set(text, numeric, text), public.fee_pay_instructions_set(text, text),
  public.my_fees(), public.finance_ledger_charge(text, text, numeric, text) to authenticated;
