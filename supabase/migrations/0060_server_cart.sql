-- A saved cart that belongs to the person, not to the phone or the browser.
--
-- Before: the cart lived only in one phone's storage, in one shared slot. It was not tied to an account, so another
-- account on the same phone could see it, and a different browser address (for example a new test link) started empty.
-- Now: each signed-in person has their own cart on the server. It stays until they buy the item or remove it themselves.
-- The app keeps a copy per account on the phone so it still opens without a connection.

create table public.cart_items (
  user_id uuid not null references public.profiles (id) on delete cascade,
  listing_id uuid not null,
  quantity integer not null default 1 check (quantity between 1 and 1000),
  data jsonb not null default '{}'::jsonb,
  added_at timestamptz not null default now(),
  primary key (user_id, listing_id)
);
alter table public.cart_items enable row level security;
revoke all on public.cart_items from public, anon, authenticated;

create function public.cart_get()
returns jsonb
language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(c.data || jsonb_build_object('listingId', c.listing_id, 'quantity', c.quantity, 'addedAt', c.added_at) order by c.added_at, c.listing_id), '[]'::jsonb)
    from public.cart_items c where c.user_id = (select auth.uid())
$$;

-- Replaces the whole cart with what the app sends (at most 30 items). Only the caller's own cart can be changed.
create function public.cart_set(p_items jsonb)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  it jsonb;
  seen uuid[] := '{}';
  lid uuid;
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' then
    raise exception 'The cart must be a list.' using errcode = 'check_violation';
  end if;
  if jsonb_array_length(p_items) > 30 then
    raise exception 'A cart can hold up to 30 items.' using errcode = 'check_violation';
  end if;
  delete from public.cart_items where user_id = uid;
  for it in select * from jsonb_array_elements(p_items) loop
    begin
      lid := (it ->> 'listingId')::uuid;
    exception when others then
      continue; -- ignore a damaged entry rather than lose the whole cart
    end;
    if lid = any (seen) then continue; end if;
    seen := seen || lid;
    insert into public.cart_items (user_id, listing_id, quantity, data, added_at)
    values (uid, lid,
            case when (it ->> 'quantity') ~ '^[0-9]{1,9}$' then least(greatest((it ->> 'quantity')::int, 1), 1000) else 1 end,
            jsonb_build_object('title', left(coalesce(it ->> 'title', ''), 200), 'price', coalesce(nullif(it ->> 'price', '')::numeric, 0),
                               'sellerName', left(coalesce(it ->> 'sellerName', ''), 120), 'imagePath', left(it ->> 'imagePath', 300)),
            coalesce(nullif(it ->> 'addedAt', '')::timestamptz, now()));
  end loop;
end;
$$;

-- An order that was requested from the cart removes that item from it.
create function public.cart_remove_item(p_listing uuid)
returns void
language sql security definer set search_path = ''
as $$ delete from public.cart_items where user_id = (select auth.uid()) and listing_id = p_listing $$;

revoke execute on function public.cart_get(), public.cart_set(jsonb), public.cart_remove_item(uuid) from public, anon, authenticated;
grant execute on function public.cart_get(), public.cart_set(jsonb), public.cart_remove_item(uuid) to authenticated;

-- Deleting an account also deletes the cart.
create or replace function public.account_delete(p_reason text default null) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  prof public.profiles;
  open_orders integer;
  biz record;
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
begin
  if uid is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  select * into prof from public.profiles where id = uid for update;
  if not found or prof.deleted_at is not null then
    raise exception 'This account is already deleted.' using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.admin_roles where user_id = uid) then
    raise exception 'Staff accounts are removed by a technical administrator, not here.' using errcode = 'check_violation';
  end if;

  select count(*) into open_orders from public.orders
   where (buyer_id = uid or seller_id = uid) and status in ('requested', 'confirmed', 'disputed');
  if open_orders > 0 then
    raise exception 'Finish or cancel your % open order(s) first, then delete your account.', open_orders using errcode = 'check_violation';
  end if;

  -- Businesses you own are deleted first (their own checks apply), then your selling account.
  for biz in select id from public.businesses where owner_id = uid loop
    perform public.business_close(biz.id, 'Owner deleted their account');
  end loop;
  if prof.seller_status <> 'none' then
    begin
      perform public.seller_account_close('Account deleted');
    exception when others then
      -- A revoked seller cannot close the selling account; the account is still deleted and the revoked state stays on record.
      null;
    end;
  end if;

  -- Personal details and private lists go. Orders, chats, reviews and verification history stay, under a neutral name.
  update public.profiles
     set display_name = 'Deleted user', bio = null, avatar_path = null, location_id = null, deleted_at = now()
   where id = uid;
  delete from public.saved_addresses where user_id = uid;
  delete from public.favourites where user_id = uid;
  delete from public.saved_searches where user_id = uid;
  delete from public.listing_views where viewer_id = uid;
  delete from public.push_tokens where user_id = uid;
  delete from public.notification_preferences where user_id = uid;
  delete from public.notifications where user_id = uid;

  -- Added in 0057: the private telephone number, invite code, marketing choice and the identity numbers and addresses typed
  -- into applications go too. Uploaded documents are already on the retention clock (selling and business closure above).
  delete from public.profile_contacts where user_id = uid;
  delete from public.referral_codes where user_id = uid;
  delete from public.marketing_consents where user_id = uid;
  delete from public.cart_items where user_id = uid;
  update public.seller_application_private set id_number = null, residential_address = null
   where application_id in (select id from public.seller_applications where user_id = uid);
  update public.business_application_private set tpin = null, rep_id_number = null, rep_phone = null
   where application_id in (select id from public.business_applications where user_id = uid);
  update public.verification_documents set purge_after = least(coalesce(purge_after, now() + interval '30 days'), now() + interval '30 days')
   where owner_id = uid and deleted_at is null;

  -- Switch sign-in off and remove the email and phone, when the auth tables allow it (they do on Supabase).
  if exists (select 1 from information_schema.columns where table_schema = 'auth' and table_name = 'users' and column_name = 'banned_until') then
    execute format($f$update auth.users set banned_until = 'infinity', email = %L, phone = null, raw_user_meta_data = '{}'::jsonb where id = %L$f$,
                   'deleted-' || uid || '@deleted.invalid', uid);
  else
    update auth.users set email = 'deleted-' || uid || '@deleted.invalid', phone = null, raw_user_meta_data = '{}'::jsonb where id = uid;
  end if;

  perform public.write_audit('account.deleted', 'profile', uid::text, jsonb_build_object('reason', why));
end;
$$;

revoke execute on function public.account_delete(text) from public, anon;
grant execute on function public.account_delete(text) to authenticated;
