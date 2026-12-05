-- Support chat pieces and notification link fixes.
--   * Support phone numbers: staff enter them once, and the app shows them to users at the end of a chat with the AI helper.
--   * A switch for the AI helper, and a per-user limit on how much it can be used.
--   * Notification links: a rejected listing opens that listing, an appeal result opens "my cases", and old rows that pointed
--     at screens that do not exist are corrected.

insert into public.platform_settings (key, value, note) values
  ('assistant.enabled', '1', 'The AI helper in the support chat. 1 = on, 0 = off. It needs the ANTHROPIC_API_KEY secret to answer; without it the chat gives fixed help text and the phone numbers.')
on conflict (key) do nothing;

create table public.support_contacts (
  id uuid primary key default gen_random_uuid(),
  label text not null check (char_length(label) between 2 and 60),
  phone text not null check (phone ~ '^\+?[0-9][0-9 ]{5,18}[0-9]$'),
  hours text check (char_length(hours) <= 100),
  sort_order integer not null default 100,
  active boolean not null default true,
  updated_at timestamptz not null default now(),
  updated_by uuid references public.profiles (id) on delete set null
);
alter table public.support_contacts enable row level security;

-- Everyone who is signed in can read the numbers that are switched on.
create function public.support_contacts_list()
returns table (id uuid, label text, phone text, hours text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  return query select c.id, c.label, c.phone, c.hours from public.support_contacts c where c.active order by c.sort_order, c.label;
end;
$$;

create function public.support_contacts_staff()
returns table (id uuid, label text, phone text, hours text, sort_order integer, active boolean)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return query select c.id, c.label, c.phone, c.hours, c.sort_order, c.active from public.support_contacts c order by c.sort_order, c.label;
end;
$$;

create function public.support_contact_save(p_id uuid, p_label text, p_phone text, p_hours text, p_sort integer, p_active boolean)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  new_id uuid;
  v_phone text := regexp_replace(btrim(coalesce(p_phone, '')), '\s+', ' ', 'g');
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if char_length(btrim(coalesce(p_label, ''))) < 2 then
    raise exception 'Give the number a name, for example "Customer support".' using errcode = 'check_violation';
  end if;
  if v_phone !~ '^\+?[0-9][0-9 ]{5,18}[0-9]$' then
    raise exception 'Enter a phone number with digits only, for example +260 97 1234567.' using errcode = 'check_violation';
  end if;
  if p_id is null then
    if (select count(*) from public.support_contacts) >= 8 then
      raise exception 'You can keep up to 8 numbers. Remove one first.' using errcode = 'check_violation';
    end if;
    insert into public.support_contacts (label, phone, hours, sort_order, active, updated_by)
    values (btrim(p_label), v_phone, nullif(btrim(coalesce(p_hours, '')), ''), coalesce(p_sort, 100), coalesce(p_active, true), uid)
    returning id into new_id;
  else
    update public.support_contacts
       set label = btrim(p_label), phone = v_phone, hours = nullif(btrim(coalesce(p_hours, '')), ''),
           sort_order = coalesce(p_sort, sort_order), active = coalesce(p_active, active), updated_at = now(), updated_by = uid
     where id = p_id returning id into new_id;
    if new_id is null then
      raise exception 'That number was not found.' using errcode = 'no_data_found';
    end if;
  end if;
  perform public.write_audit('support_contact.saved', 'support_contact', new_id::text, jsonb_build_object('label', btrim(p_label), 'phone', v_phone, 'active', coalesce(p_active, true)));
  return new_id;
end;
$$;

create function public.support_contact_delete(p_id uuid)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('support')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  delete from public.support_contacts where id = p_id;
  if not found then
    raise exception 'That number was not found.' using errcode = 'no_data_found';
  end if;
  perform public.write_audit('support_contact.deleted', 'support_contact', p_id::text, '{}');
end;
$$;

-- The AI helper: is it on, and may this person use it right now? (40 messages an hour each.)
create function public.assistant_status()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object('enabled', public.setting_bool('assistant.enabled', true));
end;
$$;

create function public.assistant_check()
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'Sign in first.' using errcode = 'insufficient_privilege';
  end if;
  if not public.setting_bool('assistant.enabled', true) then
    raise exception 'The helper is switched off right now. You can message our team instead.' using errcode = 'check_violation';
  end if;
  perform public.enforce_rate_limit('assistant', 40, 60);
end;
$$;

create function public.assistant_set(p_on boolean, p_reason text)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then
    raise exception 'Say why (at least 5 characters).' using errcode = 'check_violation';
  end if;
  update public.platform_settings set value = case when p_on then to_jsonb(1) else to_jsonb(0) end where key = 'assistant.enabled';
  perform public.write_audit('assistant.set', 'setting', 'assistant.enabled', jsonb_build_object('on', p_on, 'reason', left(btrim(p_reason), 300)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Notification links
-- ---------------------------------------------------------------------------

create or replace function public.notify_moderation()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  if old.moderation_status is distinct from new.moderation_status then
    if new.moderation_status = 'rejected' then
      perform public.notify(new.seller_id, 'listings', 'listing.rejected', 'A listing was not approved', new.title,
        '/selling/listing/' || new.id, 'moderation:' || new.id || ':rejected:' || (extract(epoch from clock_timestamp()) * 1000000)::bigint);
    elsif new.moderation_status = 'approved' and old.moderation_status in ('pending', 'rejected') and public.is_staff() then
      perform public.notify(new.seller_id, 'listings', 'listing.approved', 'Your listing was approved', new.title,
        '/listing/' || new.id, 'moderation:' || new.id || ':approved:' || (extract(epoch from clock_timestamp()) * 1000000)::bigint);
    end if;
  end if;
  return new;
end;
$$;

create or replace function public.notify_appeal_reviewed()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  perform public.notify(new.user_id, 'account', 'appeal.reviewed', 'Your appeal was reviewed',
    case new.status when 'overturned' then 'The decision was reversed.' else 'The original decision was kept.' end,
    '/account/cases', 'appeal:' || new.id || ':' || new.status);
  return new;
end;
$$;

-- Notifications already sent: point them at the right screen too.
update public.notifications set link = '/growth' where link in ('/promote/campaigns', '/settings');
update public.notifications set link = '/account/cases' where type = 'appeal.reviewed' and link = '/account';
update public.notifications
   set link = '/selling/listing/' || split_part(dedupe_key, ':', 2)
 where type = 'listing.rejected' and link = '/account'
   and split_part(dedupe_key, ':', 2) ~ '^[0-9a-f-]{36}$';

revoke execute on function
  public.support_contacts_list(), public.support_contacts_staff(),
  public.support_contact_save(uuid, text, text, text, integer, boolean), public.support_contact_delete(uuid),
  public.assistant_status(), public.assistant_check(), public.assistant_set(boolean, text)
from public, anon, authenticated;
grant execute on function
  public.support_contacts_list(), public.support_contacts_staff(),
  public.support_contact_save(uuid, text, text, text, integer, boolean), public.support_contact_delete(uuid),
  public.assistant_status(), public.assistant_check(), public.assistant_set(boolean, text)
to authenticated;
