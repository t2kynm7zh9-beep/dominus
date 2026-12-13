-- Public visibility gates discovery, not an already-established private relationship.
-- Keep established relationship chat eligibility when either profile is hidden,
-- while preserving visibility requirements for ordinary mutual-like chat.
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
          and public.can_access_relationship_content(r.id)
      )
      or (
        exists (
          select 1 from public.profiles p
          where p.id = auth.uid() and p.is_visible = true
        )
        and exists (
          select 1 from public.profiles p
          where p.id = target_user_id and p.is_visible = true
        )
        and exists (
          select 1 from public.likes a
          join public.likes b
            on b.sender_id = a.recipient_id
           and b.recipient_id = a.sender_id
          where a.sender_id = auth.uid()
            and a.recipient_id = target_user_id
        )
      )
    );
$$;

revoke all on function public.can_chat_with(uuid) from public, anon;
grant execute on function public.can_chat_with(uuid) to authenticated;

comment on function public.can_chat_with(uuid) is
  'Allows chat eligibility for age-verified, consenting, unblocked participants. Public visibility is required for mutual-like discovery chats, but not for an existing relationship chat with unrevoked relationship access.';
