-- Security: sellers must not be able to write the moderation columns of their own listings.
-- The LIVE database had full table-level INSERT/UPDATE rights on public.listings for signed-in users, so a seller could
-- set moderation_status = 'approved' on their own pending listing and skip review. The intended rights are the
-- column-level ones from migrations 0004 and 0011, which is what TEST had. This puts LIVE back to that.
-- Also: the staff-alert trigger functions from 0083 should not be callable by anyone directly.

revoke insert, update on public.listings from authenticated, anon, public;
grant insert (branch_id, business_id, category_id, condition, description, location_id, price_zmw, return_policy, title, warranty_info)
  on public.listings to authenticated;
grant update (branch_id, business_id, category_id, condition, description, location_id, price_zmw, return_policy, status, title, warranty_info)
  on public.listings to authenticated;

revoke execute on function public.notify_staff_application() from public, anon, authenticated;
revoke execute on function public.notify_staff_customer_reply() from public, anon, authenticated;
revoke execute on function public.notify_staff_listing_waiting() from public, anon, authenticated;
revoke execute on function public.notify_staff_new_appeal() from public, anon, authenticated;
revoke execute on function public.notify_staff_new_dispute() from public, anon, authenticated;
revoke execute on function public.notify_staff_new_report() from public, anon, authenticated;
revoke execute on function public.notify_staff_new_ticket() from public, anon, authenticated;
