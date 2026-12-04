-- DOMINUS explicit least-privilege API grants
-- RLS controls rows; SQL grants control which operations each API role can attempt.
-- Keep both layers in place. No browser role may access age-assurance records.

revoke all on table
  public.age_assurance,
  public.profile_consents,
  public.profiles,
  public.blocks,
  public.reports,
  public.likes
from public, anon, authenticated;

-- Verification results are written only by trusted server-side code.
-- Do not grant table access to anon or authenticated.
grant select, insert, update on table public.profile_consents to authenticated;
grant select, insert, update on table public.profiles to authenticated;
grant select, insert, delete on table public.blocks to authenticated;
grant select, insert on table public.reports to authenticated;
grant select, insert, delete on table public.likes to authenticated;

-- Do not expose internal verification helpers or trigger functions as callable API functions.
revoke execute on function public.is_age_verified(uuid) from public, anon, authenticated;
revoke execute on function public.has_active_profile_consent(uuid) from public, anon, authenticated;
revoke execute on function public.guard_profile_consent_update() from public, anon, authenticated;
revoke execute on function public.set_updated_at() from public, anon, authenticated;

-- Only the policy-facing, purpose-limited helpers are callable by signed-in users.
grant execute on function public.can_view_profile(uuid) to authenticated;
grant execute on function public.can_create_own_profile() to authenticated;
grant execute on function public.can_submit_profile_consent() to authenticated;
grant execute on function public.can_publish_own_profile() to authenticated;

-- Keep schema access limited to signed-in application users.
-- Anonymous requests have no table or function privileges above.
grant usage on schema public to authenticated;

-- Future tables created by the migration owner must not silently inherit
-- API-role privileges. Each new table must receive deliberate grants.
alter default privileges in schema public
  revoke all on tables from public, anon, authenticated;
alter default privileges in schema public
  revoke execute on functions from public, anon, authenticated;
