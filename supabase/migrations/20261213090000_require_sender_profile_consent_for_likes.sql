-- A like is a Connect action by the sender. Require the sender's active
-- sensitive-profile consent as well as the recipient's eligibility.
drop policy if exists "users send a like to an eligible profile" on public.likes;

create policy "users send a like to an eligible profile"
on public.likes
for insert
to authenticated
with check (
  sender_id = (select auth.uid())
  and public.has_active_profile_consent((select auth.uid()))
  and public.can_view_profile(recipient_id)
);
