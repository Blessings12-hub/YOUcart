-- Phase 6: the complete list of things signed-in people and signed-out visitors may WRITE straight into tables.
-- Everything else (orders, payments, fees, order status, roles, approvals, reviews' moderation, verification) can only
-- change through checked functions. If a migration adds or widens a direct write right, this test fails until the new
-- line is read and added on purpose. Row-level rules (who may change which row) are tested elsewhere.
do $$
declare actual text[]; expected text[] := array[
  'authenticated admin_approvals INSERT (action,payload,target_id,target_type)',
  'authenticated appeals INSERT (message,target_id,target_type)',
  'authenticated blocks DELETE',
  'authenticated blocks INSERT (blocked_id)',
  'authenticated business_verifications INSERT (business_id,document_path,registration_number)',
  'authenticated businesses INSERT (address_text,description,location_id,logo_path,name,slug)',
  'authenticated businesses UPDATE (address_text,description,location_id,logo_path,name)',
  'authenticated categories DELETE',
  'authenticated categories INSERT',
  'authenticated categories UPDATE',
  'authenticated dispute_evidence INSERT (dispute_id,note,storage_path)',
  'authenticated favourites DELETE',
  'authenticated favourites INSERT (listing_id)',
  'authenticated identity_verifications INSERT (document_path,document_type)',
  'authenticated listing_alerts DELETE',
  'authenticated listing_alerts UPDATE (read_at)',
  'authenticated listing_images DELETE',
  'authenticated listing_images INSERT (content_hash,listing_id,position,storage_path)',
  'authenticated listing_images UPDATE (position)',
  'authenticated listings DELETE',
  'authenticated listings INSERT (branch_id,business_id,category_id,condition,description,location_id,price_zmw,return_policy,title,warranty_info)',
  'authenticated listings UPDATE (branch_id,business_id,category_id,condition,description,location_id,price_zmw,return_policy,status,title,warranty_info)',
  'authenticated locations DELETE',
  'authenticated locations INSERT',
  'authenticated locations UPDATE',
  'authenticated messages INSERT (body,conversation_id,reply_to)',
  'authenticated messages UPDATE (read_at)',
  'authenticated platform_settings DELETE',
  'authenticated platform_settings INSERT',
  'authenticated platform_settings UPDATE',
  'authenticated profiles UPDATE (avatar_path,bio,display_name,location_id)',
  'authenticated prohibited_terms DELETE',
  'authenticated prohibited_terms INSERT',
  'authenticated prohibited_terms UPDATE',
  'authenticated reports INSERT (details,reason,target_id,target_type)',
  'authenticated reviews INSERT (comment,order_id,rating)',
  'authenticated saved_searches DELETE',
  'authenticated saved_searches INSERT (category_id,conditions,location_id,max_price,min_price,name,term)'
];
        extra text; missing text;
begin
  select array_agg(x order by x) into actual from (
    select grantee||' '||table_name||' '||privilege_type||coalesce(' ('||cols||')','') x from (
      select grantee, table_name, privilege_type, null::text cols from information_schema.role_table_grants
       where table_schema='public' and grantee in ('anon','authenticated') and privilege_type in ('INSERT','UPDATE','DELETE','TRUNCATE')
      union all
      select grantee, table_name, privilege_type, string_agg(column_name, ',' order by column_name) from information_schema.column_privileges
       where table_schema='public' and grantee in ('anon','authenticated') and privilege_type in ('INSERT','UPDATE')
         and (table_name, privilege_type, grantee) not in (select table_name, privilege_type, grantee from information_schema.role_table_grants where table_schema='public')
       group by 1,2,3
    ) y
  ) z;
  select string_agg(a, '; ') into extra from unnest(actual) a where a <> all (expected);
  select string_agg(e, '; ') into missing from unnest(expected) e where e <> all (actual);
  if extra is not null then raise exception 'SECURITY: new direct write rights that nobody approved: %', extra; end if;
  if missing is not null then raise exception 'A direct write right in the approved list no longer exists (update the list): %', missing; end if;
end $$;
