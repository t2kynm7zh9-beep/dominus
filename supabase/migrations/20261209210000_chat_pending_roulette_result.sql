-- Sub/Slave users do not open Roulette, but they can see the result
-- drawn by their Dominant in the relationship chat while it awaits approval.
-- This narrow RPC exposes only an unapproved shared result for the caller's
-- active relationship; it grants no access to the Roulette table or controls.
create or replace function public.get_my_pending_roulette_tasks(
  target_relationship_id uuid
)
returns table(
  id uuid,
  title text,
  description text,
  completion_criteria text,
  duration_minutes integer,
  interaction_mode text,
  task_options jsonb,
  created_at timestamptz
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;

  select * into rel
  from public.relationships r
  where r.id=target_relationship_id
    and r.status='active'
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for share;
  if not found then raise exception 'An active relationship is required'; end if;

  if not (
    (rel.initiator_id=auth.uid() and rel.initiator_relation_role in ('sub','slave'))
    or (rel.invitee_id=auth.uid() and rel.invitee_relation_role in ('sub','slave'))
  ) then
    raise exception 'Only the Sub/Slave participant can view pending tasks here';
  end if;

  if not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id) then
    raise exception 'Current age assurance is required';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.relationship_id=target_relationship_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  order by c.created_at desc
  limit 1;
  if not found or not public.can_chat_with(
    case when auth.uid()=conversation_row.requester_id
      then conversation_row.recipient_id else conversation_row.requester_id end
  ) then
    raise exception 'An active eligible relationship chat is required';
  end if;

  return query
  select s.id,s.title,s.description,s.completion_criteria,s.duration_minutes,
         s.interaction_mode,s.task_options,s.created_at
  from public.roulette_sessions s
  where s.relationship_id=target_relationship_id
    and s.display_mode='shared'
    and s.status='revealed'
    and s.task_sent_at is null
    and s.dominant_approved_at is null
    and s.created_by=case when rel.initiator_relation_role='dominant'
      then rel.initiator_id else rel.invitee_id end
  order by s.created_at desc
  limit 1;
end;
$$;

revoke all on function public.get_my_pending_roulette_tasks(uuid) from public,anon;
grant execute on function public.get_my_pending_roulette_tasks(uuid) to authenticated;

comment on function public.get_my_pending_roulette_tasks(uuid) is
  'Lets the Sub/Slave see the latest Dominant-drawn result in chat while it awaits approval, without granting Roulette feature or table access. No task can be accepted before the Dominant sends it.';
