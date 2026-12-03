-- Legal documents (migration 0056): versions, immutability, acceptance records, renewed acceptance, business agreement, marketing consent.
--   psql "$DATABASE_URL" -v ON_ERROR_STOP=1 -f supabase/tests/legal_documents.sql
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

create function zm_test.q(p_sql text) returns text language plpgsql security definer as $$
declare r text; begin execute p_sql into r; return r; end $$;
create function zm_test.audits(p_action text) returns text language sql security definer as $$
  select count(*)::text from public.audit_logs where action = p_action $$;
grant execute on all functions in schema zm_test to anon, authenticated, service_role;
insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-00000000000a', 'a@example.test', '{"display_name":"Anna"}', now()),
  ('00000000-0000-0000-0000-00000000000b', 'b@example.test', '{"display_name":"Bwalya"}', now()),
  ('00000000-0000-0000-0000-000000000061', 't@example.test', '{"display_name":"Tech"}', now());
insert into public.admin_roles (user_id, role) values ('00000000-0000-0000-0000-000000000061', 'tech_admin');
\set A '00000000-0000-0000-0000-00000000000a'
\set B '00000000-0000-0000-0000-00000000000b'
\set T '00000000-0000-0000-0000-000000000061'

-- Reading is open to everyone, including people not signed in.
select zm_test.act_as_guest();
select zm_test.expect_equal((select count(*)::text from public.legal_documents_current()), '9', 'all nine documents are published');
select zm_test.expect_equal(public.legal_document('terms') ->> 'title', 'Terms of Use', 'Terms readable without signing in');
select zm_test.expect_equal((select count(*)::text from public.legal_document_versions('privacy')), '1', 'version history is readable');
select zm_test.expect_error($q$select * from public.legal_documents$q$, 'the table itself is closed');
select zm_test.expect_error($q$select public.legal_accept('terms', 1, 'sign_up')$q$, 'accepting needs a signed-in user');
select zm_test.expect_error($q$select * from public.legal_pending()$q$, 'the pending list is for signed-in users');
-- No document still carries the old name or a draft marker, and none invents a company registration.
select zm_test.act_as_admin();
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.legal_documents where body::text ilike '%zedmarket%' or body::text ilike '%draft%' or body::text ilike '%yango%' or body::text ilike '%indrive%' or body::text ilike '%pacra%'$z$), '0', 'no old name, draft marker, delivery app name or invented registration');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.legal_documents where body::text ilike '%escrow%'$z$), '1', 'escrow is mentioned once, to say YOUcart is not one');

-- Accepting
select zm_test.act_as(:'A');
select zm_test.expect_equal((select count(*)::text from public.legal_pending()), '2', 'a new user must accept Terms and Privacy');
select zm_test.expect_error($q$select public.legal_accept('terms', 99, 'sign_up')$q$, 'only the current version can be accepted');
select zm_test.expect_error($q$select public.legal_accept('terms', 1, 'whenever')$q$, 'unknown place of acceptance');
select public.legal_accept('terms', 1, 'sign_up');
select public.legal_accept('terms', 1, 'sign_up');
select public.legal_accept('privacy', 1, 'sign_up');
select zm_test.expect_equal((select count(*)::text from public.legal_pending()), '0', 'nothing pending after accepting');
select zm_test.expect_equal((select count(*)::text from public.legal_my_acceptances()), '2', 'accepting twice records once');
select zm_test.act_as(:'B');
select zm_test.expect_equal((select count(*)::text from public.legal_my_acceptances()), '0', 'people only see their own records');
select zm_test.expect_error($q$select public.legal_accept('business_agreement', 1, 'business_application')$q$, 'the business agreement needs a business application');
select zm_test.act_as_admin();
select zm_test.expect_error('update public.legal_acceptances set version = 5', 'acceptance records cannot be edited');

-- Publishing a new version
select zm_test.act_as(:'A');
select zm_test.expect_error($q$select public.legal_publish('terms', 'Terms of Use', 'x y z', '[{"title":"a","points":["b"]}]'::jsonb, 'Changed payments wording')$q$, 'ordinary users cannot publish');
select zm_test.act_as(:'T', 'aal1');
select zm_test.expect_error($q$select public.legal_publish('terms', 'Terms of Use', 'x y z', '[{"title":"a","points":["b"]}]'::jsonb, 'Changed payments wording')$q$, 'publishing needs the second sign-in step');
select zm_test.act_as(:'T', 'aal2');
select zm_test.expect_error($q$select public.legal_publish('terms', 'Terms of Use', 'x y z', '[{"title":"a","points":["b"]}]'::jsonb, '')$q$, 'a change note is required');
select zm_test.expect_equal(public.legal_publish('terms', 'Terms of Use', 'The rules for using YOUcart', '[{"title":"a","points":["b"]}]'::jsonb, 'Changed payments wording')::text, '2', 'a new version is published');
select zm_test.expect_equal(zm_test.audits('legal.published'), '1', 'publishing is audited');
select zm_test.expect_equal(public.legal_document('terms', 1) ->> 'is_current', 'false', 'the old version stays readable');
select zm_test.expect_equal((select count(*)::text from public.legal_document_versions('terms')), '2', 'history shows both versions');
select zm_test.expect_error('update public.legal_documents set body = ''[{"title":"x","points":["y"]}]''::jsonb where version = 1', 'a published version cannot be edited');
select zm_test.expect_error('delete from public.legal_documents', 'a published version cannot be deleted');
select zm_test.act_as(:'A');
select zm_test.expect_equal((select string_agg(doc_type, ',') from public.legal_pending()), 'terms', 'everyone is asked to accept the new Terms again');
select public.legal_accept('terms', 2, 'update');
select zm_test.expect_equal((select count(*)::text from public.legal_my_acceptances()), '3', 'old and new acceptances are both kept');

-- Seller agreement: a new version also reaches the old table, so existing seller rules keep working
select zm_test.act_as(:'T', 'aal2');
select zm_test.expect_equal(public.legal_publish('seller_agreement', 'Seller Agreement', 'What you promise as a seller', '[{"title":"a","points":["b"]}]'::jsonb, 'Added a section')::text, '4', 'seller agreement numbering continues from the old table');
select zm_test.expect_equal((select version::text from public.seller_agreement_current()), '4', 'old table current version follows');
select zm_test.act_as(:'A');
select public.legal_accept('seller_agreement', 4, 'seller_application');
select zm_test.expect_equal(zm_test.q($z$select count(*) from public.seller_agreement_acceptances where user_id = '00000000-0000-0000-0000-00000000000a' and version = 4$z$), '1', 'acceptance reaches the seller rules');

-- Marketing consent is optional and off by default
select zm_test.expect_equal(public.marketing_consent_get()::text, 'false', 'off by default');
select public.marketing_consent_set(true);
select zm_test.expect_equal(public.marketing_consent_get()::text, 'true', 'can be turned on');
select public.marketing_consent_set(false);
select zm_test.expect_equal(public.marketing_consent_get()::text, 'false', 'can be turned off again');
select zm_test.expect_equal(zm_test.audits('marketing_consent.changed'), '2', 'every change is recorded');
select zm_test.expect_error($q$select * from public.marketing_consents$q$, 'consent table is closed');

rollback;
