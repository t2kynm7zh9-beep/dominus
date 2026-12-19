-- Trigger functions are invoked by PostgreSQL through their triggers, not by API callers.
-- Keep this trigger-only function unavailable to PUBLIC, anon, and authenticated RPC callers.
revoke all on function public.guard_participant_boundary_consent_update() from public, anon, authenticated;
