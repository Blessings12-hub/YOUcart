-- Drafts never wait in the moderation queue.
-- Bug: copying a listing (duplicate_listing) creates a draft, and the review rule marked that draft "pending".
-- It then showed as waiting for review to the seller but could not appear in the staff queue (which lists published listings only).
-- Now a draft is never "pending"; it is checked and sent to the queue when the seller publishes it.

create or replace function public.listings_before_write()
returns trigger
language plpgsql security definer set search_path = ''
as $$
declare
  seller public.profiles;
  cat public.categories;
  rec record;
  needs_review boolean := false;
  publishing boolean := false;
  content_changed boolean := true;
  high_value numeric := public.setting_numeric('moderation.high_value_zmw', 10000);
  new_seller_days numeric := public.setting_numeric('moderation.new_seller_days', 30);
  review_all boolean := public.setting_bool('moderation.review_every_listing', true);
begin
  if tg_op = 'INSERT' then
    publishing := new.status = 'active';
  else
    publishing := new.status = 'active' and old.status is distinct from 'active';
    content_changed := (new.title, new.description, new.price_zmw, new.category_id)
                       is distinct from (old.title, old.description, old.price_zmw, old.category_id);
    if new.status = 'sold' and old.status is distinct from 'sold' then
      new.sold_at := now();
    end if;
    if not publishing and not content_changed then
      return new;
    end if;
  end if;

  select * into seller from public.profiles where id = new.seller_id;
  select * into cat from public.categories where id = new.category_id;

  if not cat.is_active then
    raise exception 'That category is not open yet.' using errcode = 'check_violation';
  end if;

  if publishing then
    if seller.account_state <> 'active' then
      raise exception 'Your account cannot publish listings right now.' using errcode = 'insufficient_privilege';
    end if;
    if public.setting_bool('listing.require_contact_verification', false)
       and seller.verification_level = 'unverified' then
      raise exception 'Verify your phone and email before publishing.' using errcode = 'insufficient_privilege';
    end if;
    if tg_op = 'INSERT' or not exists (select 1 from public.listing_images where listing_id = new.id) then
      raise exception 'Add at least one photo before publishing.' using errcode = 'check_violation';
    end if;
  end if;

  for rec in select t.term, t.action from public.prohibited_terms t where t.is_active loop
    if position(lower(rec.term) in lower(new.title || ' ' || coalesce(new.description, ''))) > 0 then
      if rec.action = 'block' then
        raise exception 'This listing looks like it breaks the prohibited items policy.'
          using errcode = 'check_violation';
      end if;
      needs_review := true;
    end if;
  end loop;

  needs_review := needs_review or cat.requires_review;

  -- Every new or edited listing waits for a moderator unless staff have switched this off.
  -- A draft is not submitted yet: only the rule-based flags apply to it. Publishing re-runs this and the switch then applies.
  if review_all and new.status <> 'draft' then
    needs_review := true;
  end if;

  if new.price_zmw >= high_value
     and seller.created_at > now() - make_interval(days => new_seller_days::integer) then
    needs_review := true;
  end if;

  -- A listing a moderator rejected goes back to a person if it is edited or republished.
  if tg_op = 'UPDATE' and old.moderation_status = 'rejected' then
    needs_review := true;
  end if;

  if needs_review then
    new.moderation_status := 'pending'::public.moderation_status;
  else
    new.moderation_status := 'approved'::public.moderation_status;
  end if;
  return new;
end;
$$;

-- Repair drafts already stuck as pending.
update public.listings set moderation_status = 'approved' where status = 'draft' and moderation_status = 'pending';
