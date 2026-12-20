-- Storage rules: one person cannot read, write, replace or delete another person's files, and the support direct-read
-- rule leaves the audited verification folders closed. Uses the policies on storage.objects as written in the migrations.
begin;
create schema zm_test;
grant usage on schema zm_test to anon, authenticated, service_role;
create function zm_test.act_as(p_user uuid, p_aal text default 'aal1') returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true);
  execute 'set local role authenticated';
end $$;
create function zm_test.act_as_guest() returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', '{"role":"anon"}', true); execute 'set local role anon'; end $$;
create function zm_test.act_as_admin() returns void language plpgsql as $$
begin execute 'reset role'; perform set_config('request.jwt.claims', '', true); end $$;
create function zm_test.expect_error(p_sql text, p_what text) returns void language plpgsql as $$
begin execute p_sql; raise exception 'Expected an error but the statement worked: %', p_what;
exception when others then if sqlerrm like 'Expected an error but%' then raise; end if; end $$;
create function zm_test.expect_equal(p_actual text, p_expected text, p_what text) returns void language plpgsql as $$
begin if p_actual is distinct from p_expected then raise exception 'Wrong result for %: expected %, got %', p_what, coalesce(p_expected, 'null'), coalesce(p_actual, 'null'); end if; end $$;
create function zm_test.rows_changed(p_sql text) returns text language plpgsql as $$
declare n int; begin execute p_sql; get diagnostics n = row_count; return n::text; end $$;

insert into auth.users (id, email, raw_user_meta_data, email_confirmed_at) values
  ('00000000-0000-0000-0000-0000000000a9', 'sa@example.test', '{"display_name":"Alice"}', now()),
  ('00000000-0000-0000-0000-0000000000b9', 'sb@example.test', '{"display_name":"Bob"}', now()),
  ('00000000-0000-0000-0000-0000000000c9', 'ss@example.test', '{"display_name":"Support"}', now()),
  ('00000000-0000-0000-0000-0000000000d9', 'sm@example.test', '{"display_name":"Mod"}', now());
insert into public.admin_roles (user_id, role) values
  ('00000000-0000-0000-0000-0000000000c9', 'support'),
  ('00000000-0000-0000-0000-0000000000d9', 'moderator');

-- Files that already exist (put there as the system would).
insert into storage.objects (bucket_id, name, owner) values
  ('identity-documents', '00000000-0000-0000-0000-0000000000a9/seller/passport.jpg', '00000000-0000-0000-0000-0000000000a9'),
  ('identity-documents', '00000000-0000-0000-0000-0000000000a9/id/old-style.jpg', '00000000-0000-0000-0000-0000000000a9'),
  ('business-documents', '00000000-0000-0000-0000-0000000000a9/business/licence.pdf', '00000000-0000-0000-0000-0000000000a9'),
  ('dispute-evidence', '00000000-0000-0000-0000-0000000000a9/d1/photo.jpg', '00000000-0000-0000-0000-0000000000a9'),
  ('avatars', '00000000-0000-0000-0000-0000000000b9/me.jpg', '00000000-0000-0000-0000-0000000000b9'),
  ('listing-images', '00000000-0000-0000-0000-0000000000b9/item.jpg', '00000000-0000-0000-0000-0000000000b9');

-- 1. Uploads: only into your own folder.
select zm_test.act_as('00000000-0000-0000-0000-0000000000b9');
select zm_test.expect_error($$insert into storage.objects (bucket_id, name) values ('identity-documents', '00000000-0000-0000-0000-0000000000a9/seller/forged.jpg')$$, 'uploading into someone else''s private folder');
select zm_test.expect_error($$insert into storage.objects (bucket_id, name) values ('listing-images', '00000000-0000-0000-0000-0000000000a9/planted.jpg')$$, 'uploading into someone else''s public folder');
select zm_test.expect_error($$insert into storage.objects (bucket_id, name) values ('media-library', '00000000-0000-0000-0000-0000000000b9/x.jpg')$$, 'ordinary person uploading to the media library');
insert into storage.objects (bucket_id, name) values ('dispute-evidence', '00000000-0000-0000-0000-0000000000b9/mine.jpg');

-- 2. Reads: not other people's private files.
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id in ('identity-documents','business-documents','dispute-evidence') and name like '00000000-0000-0000-0000-0000000000a9/%'), '0', 'Bob reading Alice''s private files');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'dispute-evidence' and name like '00000000-0000-0000-0000-0000000000b9/%'), '1', 'Bob reading his own file');

-- 3. Changes: nobody can overwrite or delete private files through the API, and not other people's public files.
select zm_test.expect_equal(zm_test.rows_changed($$delete from storage.objects where bucket_id = 'dispute-evidence' and name like '00000000-0000-0000-0000-0000000000b9/%'$$), '0', 'deleting your own private file');
select zm_test.expect_equal(zm_test.rows_changed($$update storage.objects set name = name || 'x' where bucket_id = 'dispute-evidence' and name like '00000000-0000-0000-0000-0000000000b9/%'$$), '0', 'renaming your own private file');
select zm_test.act_as('00000000-0000-0000-0000-0000000000a9');
select zm_test.expect_equal(zm_test.rows_changed($$delete from storage.objects where bucket_id in ('avatars','listing-images') and name like '00000000-0000-0000-0000-0000000000b9/%'$$), '0', 'Alice deleting Bob''s public files');
select zm_test.expect_equal(zm_test.rows_changed($$update storage.objects set name = name where bucket_id in ('avatars','listing-images') and name like '00000000-0000-0000-0000-0000000000b9/%'$$), '0', 'Alice replacing Bob''s public files');
-- A path with ../ inside her own folder is just an odd name for her own file; it does not reach Bob's file.
insert into storage.objects (bucket_id, name) values ('listing-images', '00000000-0000-0000-0000-0000000000a9/../00000000-0000-0000-0000-0000000000b9/item.jpg');
select zm_test.act_as_admin();
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'listing-images' and name = '00000000-0000-0000-0000-0000000000b9/item.jpg' and owner = '00000000-0000-0000-0000-0000000000b9'), '1', 'Bob''s real file untouched by the ../ trick');

-- 4. Guests see no private files.
select zm_test.act_as_guest();
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id in ('identity-documents','business-documents','dispute-evidence','media-library')), '0', 'guest reading private files');
select zm_test.expect_error($$insert into storage.objects (bucket_id, name) values ('listing-images', 'x/y.jpg')$$, 'guest uploading');

-- 5. Staff: support (second sign-in step) cannot read the audited verification folders directly; moderators read nothing here.
select zm_test.act_as('00000000-0000-0000-0000-0000000000c9', 'aal2');
select zm_test.expect_equal((select count(*)::text from storage.objects where name like '%/seller/%' or name like '%/business/%'), '0', 'support reading verification folders directly');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id = 'dispute-evidence'), '2', 'support reading dispute evidence');
select zm_test.act_as('00000000-0000-0000-0000-0000000000c9', 'aal1');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id in ('identity-documents','business-documents','dispute-evidence')), '0', 'support without the second sign-in step');
select zm_test.act_as('00000000-0000-0000-0000-0000000000d9', 'aal2');
select zm_test.expect_equal((select count(*)::text from storage.objects where bucket_id in ('identity-documents','business-documents','dispute-evidence')), '0', 'moderator reading private files');
select zm_test.act_as_admin();
do $$ begin raise notice 'PASS: storage access checks'; end $$;
rollback;
