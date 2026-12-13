-- Chat needs a narrow, relationship-scoped view of Roulette task status.
-- Sub/Slave participants must not read Roulette tables directly; this RPC only
-- returns status for task rows already delivered to their own active chat.
create or replace function public.get_my_roulette_task_states(
  target_conversation_id uuid,
  target_session_ids uuid[]
)
returns table(
  id uuid,
  status text,
  task_sent_at timestamptz,
  relationship_id uuid
)
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_session_ids is null or cardinality(target_session_ids)>50 then
    raise exception 'Invalid task list';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id
    and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for share;

  if not found then raise exception 'An active participant chat is required'; end if;

  if not exists(
    select 1 from public.relationships r
    where r.id=conversation_row.relationship_id
      and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and public.can_chat_with(
        case when auth.uid()=conversation_row.requester_id
          then conversation_row.recipient_id else conversation_row.requester_id end
      )
  ) then
    raise exception 'An active, eligible relationship is required';
  end if;

  return query
  select s.id,s.status,s.task_sent_at,s.relationship_id
  from public.roulette_sessions s
  where s.relationship_id=conversation_row.relationship_id
    and s.id=any(target_session_ids)
    and s.task_sent_at is not null
    and exists(
      select 1 from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.roulette_session_id=s.id
    );
end;
$$;

revoke all on function public.get_my_roulette_task_states(uuid,uuid[]) from public,anon;
grant execute on function public.get_my_roulette_task_states(uuid,uuid[]) to authenticated;

comment on function public.get_my_roulette_task_states(uuid,uuid[]) is
  'Returns only the status of approved Roulette tasks already linked to messages in the caller active relationship chat. It does not grant access to Roulette sessions or the Roulette feature.';
