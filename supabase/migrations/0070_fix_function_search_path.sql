-- The Supabase security check flagged legal_acceptances_immutable for having no fixed search path.
-- It only raises an error and touches no table, so pinning an empty search path changes nothing else.
alter function public.legal_acceptances_immutable() set search_path = '';
