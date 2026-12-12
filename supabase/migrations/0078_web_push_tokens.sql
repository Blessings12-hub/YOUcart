-- Web push (iPhone and other browsers): a browser "subscription" is a longer piece of text than a phone token,
-- so web tokens may be up to 1200 characters. Phone tokens keep the old 300 limit.
alter table public.push_tokens drop constraint if exists push_tokens_token_check;
alter table public.push_tokens
  add constraint push_tokens_token_check check (
    char_length(token) between 10 and 1200 and (platform = 'web' or char_length(token) <= 300)
  );

create or replace function public.register_push_token(p_token text, p_platform text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  uid uuid := (select auth.uid());
  max_len integer := 300;
begin
  if uid is null then
    raise exception 'Not allowed.' using errcode = 'insufficient_privilege';
  end if;
  if p_platform = 'web' then
    max_len := 1200;
  end if;
  if p_platform not in ('android', 'ios', 'web')
     or char_length(coalesce(p_token, '')) < 10
     or char_length(p_token) > max_len then
    raise exception 'That does not look like a push token.' using errcode = 'invalid_parameter_value';
  end if;

  insert into public.push_tokens (user_id, token, platform, last_seen_at) values (uid, p_token, p_platform, clock_timestamp())
  on conflict (token) do update set user_id = uid, platform = excluded.platform, last_seen_at = clock_timestamp(), disabled_at = null;

  update public.push_tokens set disabled_at = now()
   where id in (
     select id from public.push_tokens where user_id = uid and disabled_at is null
      order by last_seen_at desc offset 10);
end;
$$;
