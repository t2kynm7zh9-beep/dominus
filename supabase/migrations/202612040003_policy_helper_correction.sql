-- Correct policy helper usage after restricting internal helper execution.
create or replace function public.can_create_own_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and public.is_age_verified(auth.uid())
    and public.has_active_profile_consent(auth.uid());
$$;

revoke all on function public.can_create_own_profile() from public, anon;
grant execute on function public.can_create_own_profile() to authenticated;

drop policy if exists "verified consenting adults create own profile" on public.profiles;
create policy "verified consenting adults create own profile"
on public.profiles for insert to authenticated
with check (
  id = auth.uid()
  and public.can_create_own_profile()
);

drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (
  id = auth.uid()
  and (
    is_visible = false
    or public.can_publish_own_profile()
  )
);
