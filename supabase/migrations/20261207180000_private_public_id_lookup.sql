-- Keep public IDs unenumerable through the general profiles REST endpoint.
-- Users can only retrieve their own ID or resolve one exact ID through a
-- narrowly scoped function that reuses the established profile visibility rules.

revoke select on table public.profiles from public, anon, authenticated;

grant select (
  id, handle, display_name, role, city, bio, is_visible,
  show_online_status, created_at, updated_at, avatar_path
) on table public.profiles to authenticated;

create or replace function public.get_my_public_id()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.public_id
  from public.profiles p
  where auth.uid() is not null
    and p.id = auth.uid()
  limit 1;
$$;

create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table (
  id uuid,
  handle text,
  display_name text,
  role text,
  city text,
  bio text,
  avatar_path text,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = ''
as $$
  select p.id, p.handle, p.display_name, p.role, p.city, p.bio, p.avatar_path, p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.is_visible = true
    and public.can_view_profile(p.id)
  limit 1;
$$;

revoke all on function public.get_my_public_id() from public, anon, authenticated;
revoke all on function public.lookup_profile_by_public_id(text) from public, anon, authenticated;
grant execute on function public.get_my_public_id() to authenticated;
grant execute on function public.lookup_profile_by_public_id(text) to authenticated;

comment on function public.get_my_public_id() is
  'Returns only the authenticated user own permanent DOMINUS public ID.';
comment on function public.lookup_profile_by_public_id(text) is
  'Resolves one exact shared DOMINUS ID, subject to existing profile visibility, adult eligibility, consent and block checks.';
