-- legal_my_acceptances now also says which application a business agreement was accepted for, so the app can show
-- "accepted" for the right application. (Separate migration because 0056 may already have been applied.)
drop function public.legal_my_acceptances();
create function public.legal_my_acceptances()
returns table (doc_type text, version integer, title text, context text, accepted_at timestamptz, subject_id uuid)
language sql stable security definer set search_path = ''
as $$
  select a.doc_type, a.version, d.title, a.context, a.accepted_at, a.subject_id
    from public.legal_acceptances a join public.legal_documents d on d.doc_type = a.doc_type and d.version = a.version
   where a.user_id = (select auth.uid()) order by a.accepted_at desc
$$;
revoke execute on function public.legal_my_acceptances() from public, anon, authenticated;
grant execute on function public.legal_my_acceptances() to authenticated;
