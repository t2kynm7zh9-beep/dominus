-- Allow deliberate one-to-one Connect requests without requiring mutual likes.
-- The recipient must have opted into visibility; can_view_profile checks current
-- age assurance for both users, active profile consent and mutual block state.

drop policy if exists "verified matched adults may invite" on public.relationships;

create policy "verified adults may send direct invitations"
on public.relationships for insert to authenticated
with check (
  initiator_id = auth.uid()
  and status = 'pending'
  and public.can_view_profile(invitee_id)
);
