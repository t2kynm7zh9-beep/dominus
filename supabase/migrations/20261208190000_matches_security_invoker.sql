-- Keep match results subject to the querying user's RLS policies.
alter view public.matches set (security_invoker = true);
