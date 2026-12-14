-- 0087: an ordinary user cannot learn whether two other people have blocked each other.
begin;
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000d1', 'blk-a@example.test', '{"display_name":"A"}'),
  ('00000000-0000-0000-0000-0000000000d2', 'blk-b@example.test', '{"display_name":"B"}'),
  ('00000000-0000-0000-0000-0000000000d3', 'blk-c@example.test', '{"display_name":"C"}');
insert into public.blocks (blocker_id, blocked_id) values ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2');

create schema zm_test;
grant usage on schema zm_test to authenticated;
create function zm_test.act_as(p_user uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  execute 'set local role authenticated';
end $$;

select zm_test.act_as('00000000-0000-0000-0000-0000000000d3');
do $$ begin
  if public.users_blocked('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2') then
    raise exception 'SECURITY: a stranger can see that two other people blocked each other';
  end if;
end $$;
reset role;
select zm_test.act_as('00000000-0000-0000-0000-0000000000d1');
do $$ begin
  if not public.users_blocked('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2') then
    raise exception 'A person should still see their own block';
  end if;
end $$;
rollback;
