-- Staff-only notices (staff votes, "an application was assigned to you", media review work) were filed under the customer
-- "Account" category, so they showed up in the customer inbox. File them under "staff", and make "assigned to you" open the
-- exact application instead of the general list.
do $$
declare
  f record;
  def text;
begin
  for f in
    select p.oid, p.proname
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and (p.prosrc ~ $re$'account',\s*'(staff_vote\.|verification_assigned|media\.)$re$
            or p.prosrc like '%''/trust/applications''%')
  loop
    def := pg_get_functiondef(f.oid);
    def := regexp_replace(def, $re$'account',(\s*)('staff_vote\.[a-z_]+'|'verification_assigned'|'media\.[a-z_]*'(\s*\|\|\s*new\.[a-z]+)?)$re$, $rp$'staff',\1\2$rp$, 'g');
    if f.proname = 'seller_application_assign' then
      def := replace(def, '''/trust/applications''', '''/trust/seller-application/'' || a.id');
    elsif f.proname = 'business_application_assign' then
      def := replace(def, '''/trust/applications''', '''/trust/business-application/'' || a.id');
    end if;
    execute def;
  end loop;
end $$;

-- Notices already stored for staff move to the staff inbox too.
update public.notifications n
   set category = 'staff'
 where n.category = 'account'
   and (n.type like 'staff_vote.%' or n.type = 'verification_assigned' or n.type like 'media.%')
   and exists (select 1 from public.admin_roles r where r.user_id = n.user_id);
