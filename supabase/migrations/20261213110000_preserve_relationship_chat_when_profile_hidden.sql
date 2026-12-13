-- Keep an established private relationship chat open when a participant
-- hides their profile from public CONNECT discovery. Visibility is a discovery
-- gate, not a relationship-lifecycle or private-chat revocation signal.
create or replace function public.close_chats_for_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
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
         or (
           c.relationship_id is null
           and (
             not exists (select 1 from public.profiles p where p.id = c.requester_id and p.is_visible = true)
             or not exists (select 1 from public.profiles p where p.id = c.recipient_id and p.is_visible = true)
           )
         )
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
$$;

revoke all on function public.close_chats_for_user() from public, anon, authenticated;

comment on function public.close_chats_for_user() is
  'Closes chats when age assurance, profile consent, match eligibility, or blocking is revoked. Public profile visibility gates unbound discovery chats, but does not close an established relationship chat.';
