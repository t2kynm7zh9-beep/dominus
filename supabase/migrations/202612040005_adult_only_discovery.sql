-- DOMINUS adult-only discovery guard
-- Both the viewer and the profile owner must have current server-verified age assurance.
create or replace function public.can_view_profile(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(target_user_id)
    and not exists (
      select 1 from public.blocks b
      where (b.blocker_id = auth.uid() and b.blocked_id = target_user_id)
         or (b.blocker_id = target_user_id and b.blocked_id = auth.uid())
    );
$$;
