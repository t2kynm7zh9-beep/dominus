-- A like is a Connect action by the sender. Require the sender's active
-- age-verified, consenting and visible profile as well as recipient eligibility.
drop policy if exists "users send a like to an eligible profile" on public.likes;

create policy "users send a like to an eligible profile"
on public.likes
for insert
to authenticated
with check (
  sender_id = (select auth.uid())
  and public.can_publish_own_profile()
  and exists (
    select 1
    from public.profiles own_profile
    where own_profile.id = (select auth.uid())
      and own_profile.is_visible = true
  )
  and public.can_view_profile(recipient_id)
);
