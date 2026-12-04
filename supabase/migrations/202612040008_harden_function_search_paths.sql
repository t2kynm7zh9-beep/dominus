-- DOMINUS hardened function search paths
-- All object references in these functions are schema-qualified.
-- An empty search_path prevents shadow-object resolution.

alter function public.is_age_verified(uuid) set search_path = '';
alter function public.has_active_profile_consent(uuid) set search_path = '';
alter function public.can_view_profile(uuid) set search_path = '';
alter function public.can_create_own_profile() set search_path = '';
alter function public.can_submit_profile_consent() set search_path = '';
alter function public.can_publish_own_profile() set search_path = '';

alter function public.guard_profile_consent_update() set search_path = '';
alter function public.set_updated_at() set search_path = '';
