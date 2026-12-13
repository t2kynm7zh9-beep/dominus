-- Private exact-ID lookup requires active consent from both participants.
-- Public visibility is intentionally not required: a deliberately shared ID
-- remains usable for a private connection while both accounts are eligible.
create or replace function public.lookup_profile_by_public_id(p_public_id text)
returns table(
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
as $function$
  select
    p.id,
    p.handle,
    p.display_name,
    p.role,
    p.city,
    p.bio,
    p.avatar_path,
    p.created_at
  from public.profiles p
  where auth.uid() is not null
    and p_public_id ~ '^DOM-[0-9A-F]{32}$'
    and p.public_id = p_public_id
    and p.id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid())
    and public.is_age_verified(p.id)
    and public.has_active_profile_consent(p.id)
    and not exists (
      select 1
      from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = p.id)
         or (b.blocker_id = p.id and b.blocked_id = auth.uid())
    )
  limit 1;
$function$;
