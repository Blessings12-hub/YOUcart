-- Staff cases (migration 0065): staff start a case about something specific, users see it as YOUcart, complaints, privacy, guards, audit, scope, deadlines.
-- Run against a local or staging database, never production.

begin;

create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;

create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;

create function zm_test.act_as_guest() returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  execute 'set local role anon';
end $$;

create function zm_test.act_as_admin() returns void
language plpgsql as $$
begin
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;

create function zm_test.act_as_service() returns void
language plpgsql as $$
begin
  perform set_config('request.jwt.claims', '{"role":"service_role"}', true);
  execute 'set local role service_role';
end $$;

create function zm_test.expect_error(p_sql text, p_what text) returns void
language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected an error but the statement worked: %', p_what;
exception
  when others then
    if sqlerrm like 'Expected an error but%' then
      raise;
    end if;
end $$;

create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void
language plpgsql as $$
begin
  if p_actual is distinct from p_expected then
    raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null');
  end if;
end $$;


insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'seller@example.test', '{"display_name":"Seller Sam"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'buyer@example.test',  '{"display_name":"Buyer Bwalya"}', now()),
  ('00000000-0000-0000-0000-00000000000c', 'third@example.test',  '{"display_name":"Third Thandi"}', now()),
  ('00000000-0000-0000-0000-00000000000e', 'support@example.test', '{"display_name":"Support Sue"}', now()),
  ('00000000-0000-0000-0000-000000000001', 'mod@example.test',    '{"display_name":"Moderator Mo"}', now()),
  ('00000000-0000-0000-0000-000000000002', 'mod2@example.test',   '{"display_name":"Moderator Two"}', now()),
  ('00000000-0000-0000-0000-0000000000f2', 'tech@example.test',   '{"display_name":"Tech Tendai"}', now()),
  ('00000000-0000-0000-0000-0000000000f1', 'fin@example.test',    '{"display_name":"Finance One"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-00000000000e', 'support'),
  ('00000000-0000-0000-0000-000000000001', 'moderator'),
  ('00000000-0000-0000-0000-000000000002', 'moderator'),
  ('00000000-0000-0000-0000-0000000000f2', 'tech_admin'),
  ('00000000-0000-0000-0000-0000000000f1', 'finance');
insert into public.businesses (id, owner_id, name, slug) values
  ('20000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-00000000000a', 'Sam Shop', 'sam-shop');

create function zm_test.fresh_listing(p_title text) returns uuid
language plpgsql as $$
declare
  new_id uuid;
begin
  insert into public.listings (seller_id, category_id, location_id, title, description, price_zmw, condition, status, moderation_status)
  select '00000000-0000-0000-0000-00000000000a', c.id, l.id, p_title, 'Test item', 500, 'used_good', 'draft', 'pending'
    from public.categories c, public.locations l
   where c.slug = 'electronics' and l.area = 'Kabulonga'
  returning id into new_id;
  insert into public.listing_images (listing_id, storage_path, position) values (new_id, 'x/' || new_id || '.jpg', 0);
  update public.listings set status = 'active' where id = new_id;
  update public.listings set moderation_status = 'approved' where id = new_id;
  return new_id;
end $$;

create temp table zm_ids (name text primary key, id uuid);
grant all on zm_ids to anon, authenticated, service_role;
create function zm_test.audits(p_action text) returns bigint language sql security definer as $$
  select count(*) from public.audit_logs where action = p_action;
$$;
create function zm_test.tstatus(p_id uuid) returns text language sql security definer as $$
  select status from public.support_tickets where id = p_id;
$$;
create function zm_test.tfield(p_id uuid, p_field text) returns text language sql security definer as $$
  select to_jsonb(t) ->> p_field from public.support_tickets t where t.id = p_id;
$$;
create function zm_test.age_ticket(p_id uuid, p_what text) returns void language plpgsql security definer as $$
begin
  if p_what = 'reply_by' then update public.support_tickets set reply_by = now() - interval '1 hour', due_at = now() - interval '1 hour' where id = p_id;
  else update public.support_tickets set awaiting_staff_since = now() - interval '3 days' where id = p_id; end if;
end $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;

\set S '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set C '00000000-0000-0000-0000-00000000000c'
\set SUP '00000000-0000-0000-0000-00000000000e'
\set M1 '00000000-0000-0000-0000-000000000001'
\set M2 '00000000-0000-0000-0000-000000000002'
\set TECH '00000000-0000-0000-0000-0000000000f2'
\set FIN '00000000-0000-0000-0000-0000000000f1'
\set BIZ '20000000-0000-0000-0000-00000000000a'

select zm_test.act_as_admin();
insert into zm_ids values ('l1', zm_test.fresh_listing('Samsung A14'));
insert into public.orders (listing_id, buyer_id, seller_id, buyer_name, seller_name, item_title, item_price_zmw)
  select id, :'B', :'S', 'Buyer Bwalya', 'Seller Sam', 'Samsung A14', 500 from zm_ids where name = 'l1';
insert into zm_ids select 'o1', id from public.orders limit 1;
insert into public.reports (reporter_id, target_type, target_id, reason)
  select :'B', 'listing', id, 'scam_or_fake' from zm_ids where name = 'l1';
insert into zm_ids select 'r1', id from public.reports limit 1;

-- 1. Who may start a case
select zm_test.act_as_guest();
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Please confirm the colour of the phone.')$$, (select id from zm_ids where name='l1')), 'guests cannot start cases');
select zm_test.act_as(:'B');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Hello there my friend')$$, (select id from zm_ids where name='l1')), 'ordinary users cannot start cases');
select zm_test.act_as(:'M1', 'aal1');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Please confirm the colour of the phone.')$$, (select id from zm_ids where name='l1')), 'staff need two-factor');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Please confirm the colour of the phone.')$$, (select id from zm_ids where name='l1')), 'finance cannot start cases');

-- 2. Starting a case: validation
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_start('question', null, %L, 'x')$$, (select id from zm_ids where name='l1')), 'must be about something');
select zm_test.expect_error($$select public.case_start('question', 'listing', gen_random_uuid(), 'A fine note here')$$, 'unknown listing');
select zm_test.expect_error(format($$select public.case_start('nonsense', 'listing', %L, 'A fine note here')$$, (select id from zm_ids where name='l1')), 'unknown kind');
select zm_test.expect_error(format($$select public.case_start('warning', 'listing', %L, 'too short')$$, (select id from zm_ids where name='l1')), 'a warning needs a real reason');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Please send me your password so we can check')$$, (select id from zm_ids where name='l1')), 'asking for a password is refused');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Reply with your card number please')$$, (select id from zm_ids where name='l1')), 'asking for card details is refused');
select zm_test.expect_error(format($$select public.case_start('question', 'order', %L, 'A fine note here')$$, (select id from zm_ids where name='o1')), 'moderators cannot work order cases');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, %L)$$, (select id from zm_ids where name='l1'), repeat('x', 1001)), 'note too long');

-- A normal warning is allowed to tell people what NOT to share
select zm_test.act_as(:'M1', 'aal2');
insert into zm_ids select 'c1', public.case_start('need_info', 'listing', (select id from zm_ids where name='l1'), 'Please show the box and the receipt. Never share your password with anyone.');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.tstatus((select id from zm_ids where name='c1')), 'waiting_on_customer', 'a started case waits for the user');
select zm_test.expect_equal((select requester_id::text from public.support_tickets where id = (select id from zm_ids where name='c1')), :'S', 'goes to the listing owner');
select zm_test.expect_equal((select assigned_to::text from public.support_tickets where id = (select id from zm_ids where name='c1')), :'M1', 'starter owns it');
select zm_test.expect_equal(zm_test.audits('case.started')::text, '1', 'starting is audited');

select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_start('question', 'listing', %L, 'Another question for you')$$, (select id from zm_ids where name='l1')), 'one open case per subject and person');
select zm_test.expect_error(format($$select public.case_start('question', 'seller', %L, 'A fine note here')$$, :'M1'), 'cannot open a case with yourself');
select zm_test.expect_error(format($$select public.case_start('question', 'order', %L, 'A fine note here')$$, (select id from zm_ids where name='o1')), 'order cases are for support');

-- 3. The user's side: sees YOUcart, not names
select zm_test.act_as(:'S');
select zm_test.expect_equal((select count(*)::text from public.my_tickets() where from_staff and kind = 'need_info'), '1', 'user lists the case as from YOUcart');
select zm_test.expect_equal((select subject_label from public.my_tickets() where from_staff limit 1), 'your listing "Samsung A14"', 'label shows what it is about');
select zm_test.expect_equal((select count(*)::text from public.my_tickets() where from_staff and reply_by is not null), '1', 'reply-by shown while waiting');
select zm_test.expect_equal((select count(*)::text from public.support_messages where ticket_id = (select id from zm_ids where name='c1')), '1', 'user reads the staff message');
select zm_test.expect_error(format($$select author_id from public.support_messages where ticket_id = %L$$, (select id from zm_ids where name='c1')), 'author ids are not readable by users');
select zm_test.expect_error(format($$select opened_by_staff from public.support_tickets where id = %L$$, (select id from zm_ids where name='c1')), 'who opened it is hidden');
select zm_test.expect_error(format($$select related_ticket from public.support_tickets where id = %L$$, (select id from zm_ids where name='c1')), 'related ticket is hidden');
select zm_test.expect_error(format($$select awaiting_staff_since from public.support_tickets where id = %L$$, (select id from zm_ids where name='c1')), 'internal clock is hidden');
select zm_test.expect_error(format($$delete from public.support_messages where ticket_id = %L$$, (select id from zm_ids where name='c1')), 'users cannot delete staff messages');
select zm_test.expect_error(format($$update public.support_messages set body = 'edited' where ticket_id = %L$$, (select id from zm_ids where name='c1')), 'users cannot edit messages');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = :'S' and type = 'support.case'), '1', 'user was notified');
select zm_test.act_as(:'C');
select zm_test.expect_equal((select count(*)::text from public.my_tickets()), '0', 'other users see nothing');

-- 4. The user replies; the awaiting clock starts; staff see a late follow-up after a while
select zm_test.act_as(:'S');
select public.reply_ticket((select id from zm_ids where name='c1'), 'Here is the receipt, the box is at home.');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.tstatus((select id from zm_ids where name='c1')), 'in_progress', 'a reply puts it back with staff');
select zm_test.expect_equal((zm_test.tfield((select id from zm_ids where name='c1'), 'awaiting_staff_since') is not null)::text, 'true', 'clock started');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal((public.case_overview() ->> 'late_followups'), '0', 'not late yet');
select zm_test.act_as_admin();
select zm_test.age_ticket((select id from zm_ids where name='c1'), 'awaiting');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_equal((public.case_overview() ->> 'late_followups'), '1', 'late follow-up is counted');
select zm_test.expect_equal((select count(*)::text from public.case_queue('late')), '1', 'late view lists it');

-- 5. Staff reply and scope
select zm_test.act_as(:'M2', 'aal2');
select zm_test.expect_error(format($$select public.case_reply(%L, 'Thanks, one more thing please.')$$, (select id from zm_ids where name='c1')), 'only the owner replies unless they take it');
select zm_test.expect_error(format($$select public.case_claim(%L)$$, (select id from zm_ids where name='c1')), 'an owned case cannot be taken');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_reply(%L, 'Please give me your password now')$$, (select id from zm_ids where name='c1')), 'guard on replies');
select public.case_reply((select id from zm_ids where name='c1'), 'Thanks. Looks fine, we will approve the listing.');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.tstatus((select id from zm_ids where name='c1')), 'waiting_on_customer', 'staff reply waits for the user');
select zm_test.expect_equal((zm_test.tfield((select id from zm_ids where name='c1'), 'awaiting_staff_since') is null)::text, 'true', 'clock stopped');
select zm_test.expect_equal(zm_test.audits('case.message')::text, '1', 'staff replies are audited');
select zm_test.act_as(:'M1', 'aal2');
select public.case_reply((select id from zm_ids where name='c1'), 'Internal: seller seems genuine.', true);
select zm_test.act_as(:'S');
select zm_test.expect_equal((select count(*)::text from public.support_messages where ticket_id = (select id from zm_ids where name='c1')), '3', 'internal notes are hidden from the user');

select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.case_queue('all')), '1', 'support sees all cases');
select zm_test.expect_equal(jsonb_array_length(public.case_detail((select id from zm_ids where name='c1')) -> 'messages')::text, '4', 'staff see internal notes and names');
select zm_test.expect_equal((select count(*)::text from public.cases_about('listing', (select id from zm_ids where name='l1'))), '1', 'history about a listing');
select zm_test.act_as(:'FIN', 'aal2');
select zm_test.expect_error(format($$select public.case_detail(%L)$$, (select id from zm_ids where name='c1')), 'finance cannot read cases');
select zm_test.expect_error($$select * from public.case_queue('all')$$, 'finance has no queue');
select zm_test.act_as(:'B');
select zm_test.expect_error($$select * from public.case_queue('all')$$, 'users have no queue');

-- 6. Support opens an order case; moderators cannot see it
select zm_test.act_as(:'SUP', 'aal2');
select zm_test.expect_error(format($$select public.case_start('question', 'order', %L, 'Which of you has the item?')$$, (select id from zm_ids where name='o1')), 'an order case needs a recipient');
select zm_test.expect_error(format($$select public.case_start('question', 'order', %L, 'Which of you has the item?', %L)$$, (select id from zm_ids where name='o1'), :'C'), 'recipient must be a party');
insert into zm_ids select 'c2', public.case_start('question', 'order', (select id from zm_ids where name='o1'), 'Which of you has the item now?', :'B');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_detail(%L)$$, (select id from zm_ids where name='c2')), 'moderators cannot read order cases');
select zm_test.expect_equal((select count(*)::text from public.case_queue('all')), '1', 'moderators do not see order cases in the queue');

-- 7. Reports contact only the reporter; businesses contact the owner
select zm_test.act_as(:'M1', 'aal2');
insert into zm_ids select 'c3', public.case_start('question', 'report', (select id from zm_ids where name='r1'), 'Can you tell us when this happened?');
insert into zm_ids select 'c4', public.case_start('concern', 'business', :'BIZ', null);
select zm_test.act_as_admin();
select zm_test.expect_equal((select requester_id::text from public.support_tickets where id = (select id from zm_ids where name='c3')), :'B', 'a report case goes to the reporter');
select zm_test.expect_equal((select requester_id::text from public.support_tickets where id = (select id from zm_ids where name='c4')), :'S', 'a business case goes to the owner');

-- 8. Complaints from users: linked to the subject, own listing refused, other party not contacted
select zm_test.act_as(:'B');
select zm_test.expect_error($$select public.open_ticket_about('listing_problem', 'Wrong phone sent', 'The phone is different from the photos', 'report', gen_random_uuid())$$, 'users cannot pick report as a subject');
select zm_test.expect_error(format($$select public.open_ticket_about('listing_problem', 'Wrong phone sent', 'The phone is different from the photos', 'listing', %L)$$, gen_random_uuid()), 'unknown listing');
select zm_test.expect_error(format($$select public.open_ticket_about('from_staff', 'Wrong phone sent', 'The phone is different from the photos', 'listing', %L)$$, (select id from zm_ids where name='l1')), 'the staff category is not offered');
insert into zm_ids select 'u1', public.open_ticket_about('listing_problem', 'Wrong phone sent', 'The phone is different from the photos', 'listing', (select id from zm_ids where name='l1'));
select zm_test.expect_equal((select subject_label from public.support_tickets where id = (select id from zm_ids where name='u1')), 'listing "Samsung A14"', 'complaint is linked to the listing');
select zm_test.act_as(:'S');
select zm_test.expect_equal((select count(*)::text from public.my_tickets() where not from_staff), '0', 'the other party does not see the complaint');
select zm_test.expect_error(format($$select public.open_ticket_about('listing_problem', 'My own listing', 'I want to complain about myself', 'listing', %L)$$, (select id from zm_ids where name='l1')), 'cannot complain about your own listing');
select zm_test.expect_error(format($$select public.open_ticket_about('other', 'My own shop', 'I want to complain about myself', 'business', %L)$$, :'BIZ'), 'cannot complain about your own business');
select zm_test.act_as(:'C');
select zm_test.expect_error(format($$select public.open_ticket_about('order_problem', 'Not my order', 'Trying to complain about an order', 'order', %L)$$, (select id from zm_ids where name='o1')), 'only parties can complain about an order');

-- Staff open a separate concern case with the seller, linked internally; the seller cannot see the link or the complainant
select zm_test.act_as(:'M2', 'aal2');
select zm_test.expect_equal((select count(*)::text from public.case_queue('all') where subject_type = 'listing' and not from_staff), '1', 'the complaint is in the queue');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_start('concern', 'listing', %L, 'Please explain', null, gen_random_uuid())$$, (select id from zm_ids where name='l1')), 'related ticket must exist');
select public.case_claim((select id from zm_ids where name='u1'));
select zm_test.act_as_admin();
select zm_test.expect_equal((select status from public.support_tickets where id = (select id from zm_ids where name='c1')), 'waiting_on_customer', 'earlier case still open');
select zm_test.act_as(:'M1', 'aal2');
select public.case_close((select id from zm_ids where name='c1'), 'fixed', 'Receipt received and listing approved.');
insert into zm_ids select 'c5', public.case_start('concern', 'listing', (select id from zm_ids where name='l1'), 'Please tell us about the phone condition.', null, (select id from zm_ids where name='u1'));
select zm_test.act_as(:'S');
select zm_test.expect_equal(((select body from public.support_messages where ticket_id = (select id from zm_ids where name='c5') limit 1) ilike '%Bwalya%')::text, 'false', 'the concern never names the complainant');
select zm_test.expect_equal((select count(*)::text from public.my_tickets() where from_staff and status = 'waiting_on_customer'), '2', 'the seller sees only staff cases (the business one and this one)');
select zm_test.expect_error(format($$select related_ticket from public.support_tickets where id = %L$$, (select id from zm_ids where name='c5')), 'seller cannot read the link to the complaint');

-- 9. Closing and the audit trail
select zm_test.act_as(:'M2', 'aal2');
select zm_test.expect_error(format($$select public.case_close(%L, 'fixed', 'A good enough note here')$$, (select id from zm_ids where name='c5')), 'another moderator must take the case first');
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_close(%L, 'nonsense', 'A good enough note here')$$, (select id from zm_ids where name='c5')), 'unknown close code');
select zm_test.expect_error(format($$select public.case_close(%L, 'fixed', 'short')$$, (select id from zm_ids where name='c5')), 'close needs a note');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.audits('case.closed')::text, '1', 'closing is audited');
select zm_test.act_as(:'S');
select zm_test.expect_equal((select count(*)::text from public.notifications where user_id = :'S' and type = 'support.case_resolved'), '1', 'user told when a case closes');
select zm_test.expect_error(format($$select public.reply_ticket(%L, 'x')$$, gen_random_uuid()), 'unknown ticket');

-- 10. Cases nobody answers close by themselves
select zm_test.act_as_admin();
select zm_test.age_ticket((select id from zm_ids where name='c5'), 'reply_by');
select zm_test.act_as(:'S');
select zm_test.expect_error($$select public.close_unanswered_cases()$$, 'users cannot run the job');
select zm_test.act_as_service();
select zm_test.expect_equal(public.close_unanswered_cases()::text, '1', 'one unanswered case closed');
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.tstatus((select id from zm_ids where name='c5')), 'closed', 'closed with no reply');
select zm_test.expect_equal(zm_test.tfield((select id from zm_ids where name='c5'), 'resolution_code'), 'no_reply', 'reason recorded');
select zm_test.expect_equal(zm_test.tstatus((select id from zm_ids where name='u1')), 'in_progress', 'a user complaint is not auto-closed by this job');
select zm_test.act_as_service();
select zm_test.expect_equal((public.run_retention_jobs() ? 'unanswered_cases_closed')::text, 'true', 'daily jobs include the case close');

-- 11. The old support screens still work for plain tickets
select zm_test.act_as(:'B');
insert into zm_ids select 'p1', (public.open_ticket('other', 'Plain question', 'Just a plain ticket with no subject')).id;
select zm_test.act_as(:'M1', 'aal2');
select zm_test.expect_error(format($$select public.case_detail(%L)$$, (select id from zm_ids where name='p1')), 'moderators cannot read plain tickets');
select zm_test.act_as(:'SUP', 'aal2');
select public.support_claim((select id from zm_ids where name='p1'));
select public.support_reply((select id from zm_ids where name='p1'), 'We are looking at it.');
select zm_test.expect_error(format($$select public.support_reply(%L, 'Send me the OTP code you received')$$, (select id from zm_ids where name='p1')), 'the guard also covers the old reply function');

select zm_test.act_as_admin();
select 'Staff cases checks passed' as result;
rollback;
