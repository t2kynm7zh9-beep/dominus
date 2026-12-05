-- The ruleset context guard is invoked only by its table trigger.
-- It is not an application RPC and must not be callable through PostgREST.
revoke all on function public.guard_relationship_ruleset_context() from public, anon, authenticated;
