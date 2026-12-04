-- DOMINUS policy correctness follow-up
-- A hidden profile must not be republished after age assurance expires or consent is withdrawn.
create or replace function public.can_publish_own_profile()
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

-- A reporter cannot self-assign a moderation outcome during insert.
drop policy if exists "users submit reports as themselves" on public.reports;
create policy "users submit reports as themselves"
on public.reports for insert to authenticated
with check (
  reporter_id = auth.uid()
  and status = 'received'
);
