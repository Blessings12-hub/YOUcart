-- 0043: live delivery tracking and delivery by an outside partner. BOTH ARE OFF BY DEFAULT (see 0042 for the switches).
--
-- Live tracking
--   While a delivery is picked up / on the way, a location can be sent every few seconds. The buyer (and the seller side, and support)
--   see the latest point, a short trail and, if the partner gave one, an estimated arrival. Points are only readable through
--   delivery_track_view(), which refuses when the switch is off, and old points are deleted by delivery_locations_purge().
--   Who sends the points: the seller's own app on the rider's phone (delivery_track_push), or a partner's server (the _partner function,
--   service_role only). Neither exists in the real world yet. Nothing here talks to a real company.
--
-- Partner delivery
--   The seller asks for a partner delivery. The same 4 digit PIN proof is used. A partner's server reports progress through
--   delivery_partner_update(). The partner's real technical details are NOT known yet, so this is a neutral shape to adapt later.

alter type public.delivery_provider add value if not exists 'partner';

alter table public.delivery_locations
  add column accuracy_m real check (accuracy_m is null or accuracy_m between 0 and 100000),
  add column source text not null default 'seller' check (source in ('seller', 'partner'));

-- Points were readable straight from the table while a delivery was active. Reading now goes only through delivery_track_view,
-- so the switch really switches it off.
drop policy locations_read_while_active on public.delivery_locations;
revoke select on public.delivery_locations from authenticated;

-- A point must be inside a box that covers Zambia (with a little margin). Bad GPS or a spoofed far-away point is refused.
create function public.track_point_ok(p_lat double precision, p_lng double precision) returns boolean
language sql immutable set search_path = ''
as $$ select p_lat is not null and p_lng is not null and p_lat between -18.5 and -7.9 and p_lng between 21.5 and 34.0 $$;

create function public.delivery_track_record(p_delivery uuid, p_lat double precision, p_lng double precision, p_acc real, p_source text)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  last_at timestamptz;
begin
  if not public.track_point_ok(p_lat, p_lng) then
    raise exception 'That location is not inside Zambia.' using errcode = 'check_violation';
  end if;
  select max(recorded_at) into last_at from public.delivery_locations where delivery_id = p_delivery;
  -- Too soon after the last point: ignore it quietly (not an error, the app just keeps sending).
  if last_at is not null and last_at > clock_timestamp() - interval '5 seconds' then
    return jsonb_build_object('ok', true, 'saved', false);
  end if;
  insert into public.delivery_locations (delivery_id, lat, lng, accuracy_m, source, recorded_at)
  values (p_delivery, p_lat, p_lng, p_acc, p_source, clock_timestamp());
  return jsonb_build_object('ok', true, 'saved', true);
end;
$$;

-- The seller side sends the rider's location.
create function public.delivery_track_push(p_delivery uuid, p_lat double precision, p_lng double precision, p_acc real default null)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.deliveries;
  o public.orders;
begin
  if not public.feature_on('delivery.live_tracking.enabled') then
    raise exception 'Live tracking is not switched on yet.' using errcode = 'check_violation';
  end if;
  select * into d from public.deliveries where id = p_delivery;
  if not found then
    raise exception 'Delivery not found.' using errcode = 'no_data_found';
  end if;
  select * into o from public.orders where id = d.order_id;
  if not public.order_is_seller_side(o) then
    raise exception 'This is not your delivery.' using errcode = 'insufficient_privilege';
  end if;
  if d.status not in ('picked_up', 'in_transit') then
    raise exception 'Location can be shared once the item is picked up.' using errcode = 'check_violation';
  end if;
  return public.delivery_track_record(d.id, p_lat, p_lng, p_acc, 'seller');
end;
$$;

-- What the buyer sees on the map screen.
create function public.delivery_track_view(p_order uuid) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  o public.orders;
  d public.deliveries;
  last_pt record;
  trail jsonb;
begin
  if not public.feature_on('delivery.live_tracking.enabled') then
    return jsonb_build_object('enabled', false);
  end if;
  select * into o from public.orders where id = p_order;
  if not found then return null; end if;
  if not (o.buyer_id = uid or public.order_is_seller_side(o) or public.has_staff_role('support')) then
    raise exception 'This is not your order.' using errcode = 'insufficient_privilege';
  end if;
  select * into d from public.deliveries where order_id = p_order order by created_at desc limit 1;
  if not found or d.status not in ('assigned', 'at_pickup', 'picked_up', 'in_transit') then
    return jsonb_build_object('enabled', true, 'active', false);
  end if;
  select lat, lng, recorded_at into last_pt from public.delivery_locations where delivery_id = d.id order by recorded_at desc limit 1;
  select coalesce(jsonb_agg(jsonb_build_object('lat', t.lat, 'lng', t.lng, 'at', t.recorded_at) order by t.recorded_at), '[]') into trail
    from (select lat, lng, recorded_at from public.delivery_locations
           where delivery_id = d.id and recorded_at > now() - interval '6 hours' order by recorded_at desc limit 30) t;
  return jsonb_build_object(
    'enabled', true, 'active', true, 'status', d.status, 'rider_name', d.rider_name,
    'last', case when last_pt.lat is null then null else jsonb_build_object('lat', last_pt.lat, 'lng', last_pt.lng, 'at', last_pt.recorded_at) end,
    'stale', last_pt.recorded_at is null or last_pt.recorded_at < now() - interval '2 minutes',
    'eta', d.estimated_arrival, 'eta_source', d.estimated_arrival_source, 'trail', trail);
end;
$$;

-- Delete old points. Run it on a schedule (for example daily). Location history is personal data: keep it short.
create function public.delivery_locations_purge(p_keep_days integer default 7) returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  n integer;
begin
  delete from public.delivery_locations where recorded_at < now() - make_interval(days => least(greatest(coalesce(p_keep_days, 7), 1), 90));
  get diagnostics n = row_count;
  return n;
end;
$$;

-- ---------------------------------------------------------------------------
-- Partner delivery
-- ---------------------------------------------------------------------------

create function public.delivery_partner_request(p_order uuid, p_pickup text) returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  o public.orders;
  new_id uuid;
  pin text := lpad((floor(random() * 10000))::integer::text, 4, '0');
  pickup text := nullif(btrim(coalesce(p_pickup, '')), '');
begin
  if not public.feature_on('delivery.partner.enabled') then
    raise exception 'Partner delivery is not switched on yet.' using errcode = 'check_violation';
  end if;
  o := public.order_lock(p_order);
  if not public.order_is_seller_side(o) then
    raise exception 'This is not your order.' using errcode = 'insufficient_privilege';
  end if;
  if o.fulfilment <> 'delivery' or o.status <> 'confirmed' or o.handed_over_at is not null then
    raise exception 'A delivery can only be requested for a confirmed order that is to be delivered.' using errcode = 'check_violation';
  end if;
  if exists (select 1 from public.deliveries d where d.order_id = o.id and d.status not in ('cancelled', 'failed')) then
    raise exception 'This order already has a delivery.' using errcode = 'check_violation';
  end if;
  if pickup is null or char_length(pickup) > 300 then
    raise exception 'Say where the item will be picked up (up to 300 characters).' using errcode = 'check_violation';
  end if;
  insert into public.deliveries (order_id, seller_id, buyer_id, provider, status, pickup_address, destination_address)
  values (o.id, o.seller_id, o.buyer_id, 'partner', 'requested', pickup, o.delivery_address)
  returning id into new_id;
  insert into public.delivery_pins (delivery_id, pin) values (new_id, pin);
  perform public.delivery_event_add(new_id, 'requested', 'seller', 'Partner delivery requested.');
  perform public.notify(o.buyer_id, 'orders', 'delivery_requested', 'Delivery requested',
    'A delivery partner will be arranged. Open the order to follow it.', '/order/' || o.id, 'delivery_requested:' || new_id);
  return new_id;
end;
$$;

-- Called by the partner's server (service_role). Steps only go forward. "delivered" needs the buyer's PIN.
create function public.delivery_partner_update(p_delivery uuid, p_status public.delivery_status, p_note text default null,
                                               p_pin text default null, p_rider text default null) returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.deliveries;
  real_pin text;
  rank_old integer;
  rank_new integer;
  note text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
begin
  if not public.feature_on('delivery.partner.enabled') then
    raise exception 'Partner delivery is not switched on yet.' using errcode = 'check_violation';
  end if;
  select * into d from public.deliveries where id = p_delivery and provider::text = 'partner' for update;
  if not found then
    raise exception 'Delivery not found.' using errcode = 'no_data_found';
  end if;
  if d.status in ('delivered', 'cancelled', 'failed') then
    raise exception 'This delivery is already finished.' using errcode = 'check_violation';
  end if;
  if p_status in ('cancelled', 'failed') then
    if note is null then
      raise exception 'Say why.' using errcode = 'check_violation';
    end if;
    update public.deliveries set status = p_status, status_reason = note where id = d.id;
    perform public.delivery_event_add(d.id, p_status, 'provider', note);
    perform public.notify(d.buyer_id, 'orders', 'delivery_' || p_status::text, 'Delivery problem', left(note, 200),
      '/order/' || d.order_id, 'delivery_' || p_status::text || ':' || d.id);
    return jsonb_build_object('ok', true);
  end if;
  rank_old := array_position(array['requested', 'assigned', 'at_pickup', 'picked_up', 'in_transit', 'delivered'], d.status::text);
  rank_new := array_position(array['requested', 'assigned', 'at_pickup', 'picked_up', 'in_transit', 'delivered'], p_status::text);
  if rank_new is null or rank_new <= rank_old then
    raise exception 'That step is not allowed after "%".', d.status using errcode = 'check_violation';
  end if;
  if p_status = 'delivered' then
    if d.status not in ('picked_up', 'in_transit') then
      raise exception 'The item must be picked up first.' using errcode = 'check_violation';
    end if;
    if d.pin_attempts >= 5 then
      raise exception 'Too many wrong PINs. Ask support to help.' using errcode = 'check_violation';
    end if;
    select pin into real_pin from public.delivery_pins where delivery_id = d.id;
    if real_pin is distinct from btrim(coalesce(p_pin, '')) then
      update public.deliveries set pin_attempts = pin_attempts + 1 where id = d.id;
      return jsonb_build_object('ok', false, 'attempts_left', greatest(5 - d.pin_attempts - 1, 0));
    end if;
    update public.deliveries set status = 'delivered' where id = d.id;
    perform public.delivery_event_add(d.id, 'delivered', 'provider', 'Delivered. The buyer''s PIN was entered as proof.');
    perform public.mark_handed_over(d.order_id);
    return jsonb_build_object('ok', true);
  end if;
  update public.deliveries set status = p_status, rider_name = coalesce(nullif(btrim(p_rider), ''), rider_name) where id = d.id;
  perform public.delivery_event_add(d.id, p_status, 'provider', coalesce(note, 'Update from the delivery partner.'));
  perform public.notify(d.buyer_id, 'orders', 'delivery_' || p_status::text, 'Delivery update',
    coalesce(note, 'Your delivery is now: ' || replace(p_status::text, '_', ' ') || '.'), '/order/' || d.order_id,
    'delivery_' || p_status::text || ':' || d.id);
  return jsonb_build_object('ok', true);
end;
$$;

create function public.delivery_partner_eta(p_delivery uuid, p_arrival timestamptz) returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.feature_on('delivery.partner.enabled') then
    raise exception 'Partner delivery is not switched on yet.' using errcode = 'check_violation';
  end if;
  if p_arrival is null or p_arrival < now() - interval '1 hour' or p_arrival > now() + interval '3 days' then
    raise exception 'That arrival time does not make sense.' using errcode = 'check_violation';
  end if;
  update public.deliveries set estimated_arrival = p_arrival, estimated_arrival_source = 'provider'
   where id = p_delivery and provider::text = 'partner' and status not in ('delivered', 'cancelled', 'failed');
  if not found then
    raise exception 'Delivery not found.' using errcode = 'no_data_found';
  end if;
end;
$$;

create function public.delivery_track_push_partner(p_delivery uuid, p_lat double precision, p_lng double precision, p_acc real default null)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  d public.deliveries;
begin
  if not (public.feature_on('delivery.live_tracking.enabled') and public.feature_on('delivery.partner.enabled')) then
    raise exception 'Live tracking is not switched on yet.' using errcode = 'check_violation';
  end if;
  select * into d from public.deliveries where id = p_delivery and provider::text = 'partner';
  if not found or d.status not in ('picked_up', 'in_transit') then
    raise exception 'Delivery not found or not on the way.' using errcode = 'no_data_found';
  end if;
  return public.delivery_track_record(d.id, p_lat, p_lng, p_acc, 'partner');
end;
$$;

revoke execute on function public.track_point_ok(double precision, double precision),
  public.delivery_track_record(uuid, double precision, double precision, real, text),
  public.delivery_track_push(uuid, double precision, double precision, real), public.delivery_track_view(uuid),
  public.delivery_locations_purge(integer), public.delivery_partner_request(uuid, text),
  public.delivery_partner_update(uuid, public.delivery_status, text, text, text), public.delivery_partner_eta(uuid, timestamptz),
  public.delivery_track_push_partner(uuid, double precision, double precision, real)
  from public, anon, authenticated;
grant execute on function public.delivery_track_push(uuid, double precision, double precision, real), public.delivery_track_view(uuid),
  public.delivery_partner_request(uuid, text) to authenticated;
grant execute on function public.delivery_partner_update(uuid, public.delivery_status, text, text, text),
  public.delivery_partner_eta(uuid, timestamptz), public.delivery_track_push_partner(uuid, double precision, double precision, real),
  public.delivery_locations_purge(integer) to service_role;
