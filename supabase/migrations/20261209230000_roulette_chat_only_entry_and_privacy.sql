-- Finalize the chat-only entry point and remove the legacy pre-approval task leak.
-- New sessions must be private unless the creator explicitly sends them to chat.
alter table public.roulette_sessions
  alter column delivery_mode set default 'local';

-- The approved chat delivery RPC locks the session and checks task_sent_at.
-- This index is the final database-level guarantee against duplicate task messages.
create unique index if not exists chat_messages_one_roulette_delivery_idx
  on public.chat_messages(roulette_session_id)
  where roulette_session_id is not null;

-- The former pending-result RPC exposed an unapproved task to the other participant.
-- The new flow reveals task content only through an explicitly created chat message.
revoke all on function public.get_my_pending_roulette_tasks(uuid)
  from public, anon, authenticated;

-- Disable the former shared-round creator. All new rounds must use the
-- private-by-default creator and explicit delivery flow above.
revoke all on function public.create_roulette_session(uuid,text,text)
  from public, anon, authenticated;

-- Roulette can only be initiated from an active relationship chat. The browser
-- exposes the button only in the eligible participant's chat profile; this
-- database check prevents direct RPC calls from bypassing that placement rule.
create or replace function public.create_dominant_roulette_session(
  target_relationship_id uuid,
  target_category text,
  target_mode text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  caller_relation_role text;
  other_relation_role text;
  undecided boolean;
  chosen public.roulette_activity_pool%rowtype;
  new_session_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_category not in ('discipline','reward','challenge','service','mental','competition','surprise')
     or target_mode not in ('remote','in_person') then
    raise exception 'Invalid Roulette category or context';
  end if;

  select * into rel from public.relationships r
  where r.id = target_relationship_id for update;

  if not found or rel.status <> 'active'
     or auth.uid() not in (rel.initiator_id,rel.invitee_id) then
    raise exception 'An active relationship is required';
  end if;
  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Both participants must have current age assurance';
  end if;
  if not exists (
    select 1 from public.chat_conversations c
    where c.relationship_id=target_relationship_id
      and c.status='active'
      and auth.uid() in (c.requester_id,c.recipient_id)
  ) then
    raise exception 'Open the active relationship chat before using Roulette';
  end if;

  caller_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.initiator_relation_role,'undefined')
    else coalesce(rel.invitee_relation_role,'undefined') end;
  other_relation_role := case when auth.uid() = rel.initiator_id
    then coalesce(rel.invitee_relation_role,'undefined')
    else coalesce(rel.initiator_relation_role,'undefined') end;
  undecided := coalesce(rel.initiator_relation_role,'undefined') = 'undefined'
    and coalesce(rel.invitee_relation_role,'undefined') = 'undefined';

  if not (undecided or (caller_relation_role = 'dominant'
      and other_relation_role in ('sub','slave'))) then
    raise exception 'Roulette is available to both participants while undecided, or to the assigned Top';
  end if;

  select * into chosen from public.roulette_activity_pool p
  where p.category = target_category and p.active = true
    and p.mode in (target_mode,'hybrid')
  order by random() limit 1;
  if not found then
    raise exception 'No Roulette activities available for this category and context';
  end if;

  insert into public.roulette_sessions(
    relationship_id,created_by,category,status,activity_id,title,description,
    duration_minutes,intensity,mode,completion_criteria,revealed_at,resolved_at,
    interaction_mode,display_mode,delivery_mode
  ) values (
    target_relationship_id,auth.uid(),target_category,'revealed',chosen.id,
    chosen.title,chosen.description,chosen.duration_minutes,chosen.intensity,
    chosen.mode,chosen.completion_criteria,now(),null,target_mode,'shared','local'
  ) returning id into new_session_id;

  return new_session_id;
end;
$$;

revoke all on function public.create_dominant_roulette_session(uuid,text,text) from public,anon;
grant execute on function public.create_dominant_roulette_session(uuid,text,text) to authenticated;
