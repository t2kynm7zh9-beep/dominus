-- Revoke direct API execution of boundary trigger functions.
-- Trigger execution does not require client EXECUTE privileges.

revoke all on function public.require_boundary_consent_for_profile() from public, anon, authenticated;
revoke all on function public.withdraw_boundary_profile_on_consent_withdrawal() from public, anon, authenticated;
