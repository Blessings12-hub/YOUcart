-- 0069: commission for sales that happen outside YOUcart's own order flow.
--
-- Buyers and sellers agree a sale in chat and the buyer pays the seller directly. When the seller marks the listing SOLD,
-- and a buyer had written to them about it, YOUcart records the commission as owed and tells the seller:
--   "You owe K__ commission for <item>. Please pay within N days to keep posting new listings."
-- The N days are the existing "days a fee may stay unpaid" setting (migration 0068); the seller is blocked from publishing
-- new listings when it passes, and paying lifts the block.
--
--   * Nothing happens while the commission switch (fees.commission.enabled) is off.
--   * Sales that went through an order in YOUcart are skipped here: the order flow already records their commission.
--   * One charge per listing, ever. Marking it sold, unsold and sold again does not charge twice.
--   * It needs a message from a buyer on that listing. A listing marked sold with no chat at all is not charged.
--
-- Known gap: a seller who never marks the item sold (pauses or removes it instead) is not charged. Only the seller knows.

alter table public.ledger_entries add column listing_id uuid references public.listings (id) on delete set null;
create unique index ledger_one_per_listing_kind on public.ledger_entries (listing_id, kind) where listing_id is not null;
create index ledger_listing_idx on public.ledger_entries (listing_id);

create function public.listing_sold_commission() returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  pct numeric := public.setting_numeric('fees.commission.percent', 4);
  days numeric := public.setting_numeric('fees.debt_overdue_days', 0);
  fee numeric(12, 2);
  made uuid;
  body text;
begin
  if not public.feature_on('fees.commission.enabled') then return new; end if;
  if new.status is distinct from 'sold' or old.status is not distinct from 'sold' then return new; end if;

  -- A sale made through a YOUcart order already has its commission recorded there.
  if exists (select 1 from public.orders o where o.listing_id = new.id and o.status <> 'cancelled') then return new; end if;

  -- A buyer must have written to the seller about this item.
  if not exists (
    select 1 from public.conversations c join public.messages m on m.conversation_id = c.id and m.sender_id = c.buyer_id
     where c.listing_id = new.id
  ) then return new; end if;

  fee := round(new.price_zmw * pct / 100, 2);
  if fee is null or fee <= 0 then return new; end if;

  insert into public.ledger_entries (kind, user_id, business_id, listing_id, amount_zmw, note)
  values ('commission', new.seller_id, new.business_id, new.id, fee, left('Sold after a chat with a buyer: ' || new.title, 300))
  on conflict (listing_id, kind) where listing_id is not null do nothing
  returning id into made;
  if made is null then return new; end if;

  body := 'You sold "' || left(new.title, 60) || '" after a chat on YOUcart. '
       || case when days > 0
            then 'Please pay within ' || days::integer || ' days to keep posting new listings.'
            else 'Open My fees to see how to pay.' end;
  perform public.notify(new.seller_id, 'account', 'commission_due', 'You owe K' || to_char(fee, 'FM999999990.00') || ' commission',
                        body, '/fees', 'commission-listing-' || new.id::text);
  return new;
end;
$$;

create trigger listings_sold_commission after update of status on public.listings
  for each row execute function public.listing_sold_commission();

revoke execute on function public.listing_sold_commission() from public, anon, authenticated;
