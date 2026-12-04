-- DOMINUS RLS hardening follow-up
-- Keep internal verification/consent helpers private; expose only purpose-limited checks.

create or replace function public.can_submit_profile_consent()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select auth.uid() is not null and public.is_age_verified(auth.uid());
$$;

create or replace function public.can_publish_own_profile()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select
    auth.uid() is not null
    and (
      not coalesce((
        select p.is_visible from public.profiles p where p.id = auth.uid()
      ), false)
      or (
        public.is_age_verified(auth.uid())
        and public.has_active_profile_consent(auth.uid())
      )
    );
$$;

revoke all on function public.is_age_verified(uuid) from public, anon, authenticated;
revoke all on function public.has_active_profile_consent(uuid) from public, anon, authenticated;
revoke all on function public.can_view_profile(uuid) from public, anon;
revoke all on function public.can_submit_profile_consent() from public, anon;
revoke all on function public.can_publish_own_profile() from public, anon;

grant execute on function public.can_view_profile(uuid) to authenticated;
grant execute on function public.can_submit_profile_consent() to authenticated;
grant execute on function public.can_publish_own_profile() to authenticated;

drop policy if exists "verified adults may record their own consent" on public.profile_consents;
create policy "verified adults may record their own consent"
on public.profile_consents for insert to authenticated
with check (
  user_id = auth.uid()
  and purpose = 'sensitive_profile'
  and public.can_submit_profile_consent()
);

drop policy if exists "users update own profile" on public.profiles;
create policy "users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid())
with check (
  id = auth.uid()
  and (
    is_visible = false
    or (
      public.is_age_verified(auth.uid())
      and public.has_active_profile_consent(auth.uid())
    )
  )
);

-- Blocked relationships should not expose old like records in either direction.
drop policy if exists "users read likes they sent or received" on public.likes;
create policy "users read likes they sent or received"
on public.likes for select to authenticated
using (
  (sender_id = auth.uid() or recipient_id = auth.uid())
  and not exists (
    select 1 from public.blocks b
    where (b.blocker_id = sender_id and b.blocked_id = recipient_id)
       or (b.blocker_id = recipient_id and b.blocked_id = sender_id)
  )
);
