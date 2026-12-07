-- Let an accepted DOMINUS relationship authorize private chat without a CONNECT match.
-- Mutual likes remain a separate route for future discovery-based chat, but are not
-- required once both people have accepted a relationship invitation.

create or replace function public.can_chat_with(target_user_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    auth.uid() is not null
    and target_user_id is not null
    and target_user_id <> auth.uid()
    and public.is_age_verified(auth.uid())
    and public.is_age_verified(target_user_id)
    and public.has_active_profile_consent(auth.uid())
    and public.has_active_profile_consent(target_user_id)
    and exists (
      select 1 from public.profiles p
      where p.id = auth.uid() and p.is_visible = true
    )
    and exists (
      select 1 from public.profiles p
      where p.id = target_user_id and p.is_visible = true
    )
    and not exists (
      select 1 from public.blocks bl
      where (bl.blocker_id = auth.uid() and bl.blocked_id = target_user_id)
         or (bl.blocker_id = target_user_id and bl.blocked_id = auth.uid())
    )
    and (
      exists (
        select 1 from public.relationships r
        where r.status in ('active','paused','ended')
          and auth.uid() in (r.initiator_id,r.invitee_id)
          and target_user_id in (r.initiator_id,r.invitee_id)
          and r.initiator_id <> r.invitee_id
      )
      or exists (
        select 1 from public.likes a
        join public.likes b
          on b.sender_id = a.recipient_id
         and b.recipient_id = a.sender_id
        where a.sender_id = auth.uid()
          and a.recipient_id = target_user_id
      )
    );
$$;

-- Removing a like must not terminate a chat whose access is grounded in
-- an independently accepted relationship. Consent withdrawal, hiding a profile,
-- loss of age assurance, and blocking continue to close chats.
drop trigger if exists close_chats_after_unlike on public.likes;
