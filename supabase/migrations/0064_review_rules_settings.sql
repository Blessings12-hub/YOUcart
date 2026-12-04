-- Staff can read and change the review rules from the app (they were only reachable by hand in the database).
-- Only these keys, only inside these limits, always with a reason, always in the audit log. Technical admins only.

create function public.review_rules_status() returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  if not (public.has_staff_role('tech_admin') or public.has_staff_role('moderator')) then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  return jsonb_build_object(
    'review_every_listing', public.setting_bool('moderation.review_every_listing', true),
    'trusted_skip_review', public.setting_bool('moderation.trusted_skip_review', false),
    'trusted_min_sales', public.setting_numeric('moderation.trusted_min_sales', 5),
    'risk_threshold', public.setting_numeric('moderation.risk_threshold', 2),
    'proof_days', public.setting_numeric('moderation.proof_days', 7),
    'promotion_min_sales', public.setting_numeric('promotion.min_sales', 3),
    'high_value_zmw', public.setting_numeric('moderation.high_value_zmw', 10000)
  );
end;
$$;

create function public.review_rule_set(p_key text, p_value numeric, p_reason text) returns void
language plpgsql security definer set search_path = ''
as $$
declare
  why text := left(nullif(btrim(coalesce(p_reason, '')), ''), 300);
  lo numeric;
  hi numeric;
  is_switch boolean := p_key in ('moderation.review_every_listing', 'moderation.trusted_skip_review');
begin
  if not public.has_staff_role('tech_admin') then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  case p_key
    when 'moderation.review_every_listing' then lo := 0; hi := 1;
    when 'moderation.trusted_skip_review' then lo := 0; hi := 1;
    when 'moderation.trusted_min_sales' then lo := 1; hi := 100;
    when 'moderation.risk_threshold' then lo := 1; hi := 10;
    when 'moderation.proof_days' then lo := 1; hi := 30;
    when 'promotion.min_sales' then lo := 0; hi := 50;
    when 'moderation.high_value_zmw' then lo := 100; hi := 1000000;
    else raise exception 'That rule cannot be changed here.' using errcode = 'check_violation';
  end case;
  if p_value is null or p_value < lo or p_value > hi or (is_switch and p_value not in (0, 1)) then
    raise exception 'Enter a value from % to %.', lo, hi using errcode = 'check_violation';
  end if;
  if why is null or char_length(why) < 5 then
    raise exception 'Say why you are changing this.' using errcode = 'check_violation';
  end if;
  insert into public.platform_settings (key, value) values (p_key, to_jsonb(p_value))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  perform public.write_audit('review_rule.set', 'setting', p_key, jsonb_build_object('value', p_value, 'reason', why));
end;
$$;

revoke execute on function public.review_rules_status(), public.review_rule_set(text, numeric, text) from public, anon, authenticated;
grant execute on function public.review_rules_status(), public.review_rule_set(text, numeric, text) to authenticated;
