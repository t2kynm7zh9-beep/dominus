-- A direct Connect request is a deliberate contact request, not anonymous outreach.
-- Both parties must have an independently age-verified, consented, visible profile.
drop policy if exists "verified adults may send direct invitations" on public.relationships;

create policy "visible verified adults may send direct invitations"
on public.relationships for insert to authenticated
with check (
  initiator_id = (select auth.uid())
  and status = 'pending'
  and public.can_create_own_profile()
  and exists (
    select 1
    from public.profiles own_profile
    where own_profile.id = (select auth.uid())
      and own_profile.is_visible = true
  )
  and public.can_view_profile(invitee_id)
);

