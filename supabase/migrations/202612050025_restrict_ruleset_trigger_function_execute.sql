-- Trigger functions are invoked by PostgreSQL through their trigger,
-- not through the public PostgREST RPC surface. Existing trigger execution
-- is unaffected when direct EXECUTE grants are revoked.
revoke all on function public.guard_relationship_ruleset_context() from public, anon, authenticated;
