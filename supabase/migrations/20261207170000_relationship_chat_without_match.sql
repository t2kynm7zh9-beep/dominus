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

-- Preserve the existing cleanup trigger, but make its access test aware of
-- accepted relationships. Removing a discovery like must not terminate a chat
-- independently authorized by an active relationship. Other safeguards remain.
create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  target_user_id uuid;
begin
  if tg_table_name = 'blocks' then
    target_user_id := new.blocker_id;
  elsif tg_table_name = 'profile_consents' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'age_assurance' then
    target_user_id := new.user_id;
  elsif tg_table_name = 'likes' then
    target_user_id := old.sender_id;
  elsif tg_table_name = 'profiles' then
    target_user_id := new.id;
  end if;

  if target_user_id is not null then
    update public.chat_conversations c
       set status = 'closed', closed_at = now()
     where c.status in ('pending','active')
       and (c.requester_id = target_user_id or c.recipient_id = target_user_id)
       and (
         not public.is_age_verified(c.requester_id)
         or not public.is_age_verified(c.recipient_id)
         or not public.has_active_profile_consent(c.requester_id)
         or not public.has_active_profile_consent(c.recipient_id)
         or not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
         or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
         or (
           not exists (
             select 1 from public.likes a
             join public.likes b on b.sender_id = a.recipient_id and b.recipient_id = a.sender_id
             where a.sender_id = c.requester_id and a.recipient_id = c.recipient_id
           )
           and not exists (
             select 1 from public.relationships r
             where r.status in ('active','paused','ended')
               and c.requester_id in (r.initiator_id,r.invitee_id)
               and c.recipient_id in (r.initiator_id,r.invitee_id)
           )
         )
         or exists (
           select 1 from public.blocks b
           where (b.blocker_id = c.requester_id and b.blocked_id = c.recipient_id)
              or (b.blocker_id = c.recipient_id and b.blocked_id = c.requester_id)
         )
       );
  end if;
  return new;
end;
$function$;
