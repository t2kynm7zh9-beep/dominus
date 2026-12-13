-- Restrict profile writes to editable columns; public_id and account timestamps
-- are server-managed. INSERT/UPDATE table grants would otherwise implicitly
-- grant column-level writes to public_id despite its trigger.
revoke insert, update on table public.profiles from public, anon, authenticated;

grant insert (
  id, handle, display_name, role, city, bio, is_visible, show_online_status, avatar_path
) on table public.profiles to authenticated;

grant update (
  handle, display_name, role, city, bio, is_visible, show_online_status, avatar_path
) on table public.profiles to authenticated;
