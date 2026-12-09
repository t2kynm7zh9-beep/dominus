-- Remove chat-level emergency shortcuts that undermine agreed roleplay protocols.
-- Participants retain their real-world ability to withdraw consent, leave, or end a relationship;
-- the app does not create an always-visible communication bypass during a configured silence.

drop trigger if exists notify_chat_safety_signal on public.chat_messages;
drop function if exists public.notify_chat_safety_signal();
drop function if exists public.send_chat_safety_signal(uuid,text);

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit smallint;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
begin
  if new.sender_id is distinct from auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and auth.uid() in (r.initiator_id,r.invitee_id)
    and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
    and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
  for update;

  if not found or relationship_row.status<>'active' then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %', silence_until;
    end if;

    message_limit:=relationship_row.submissive_message_limit;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant'
        then relationship_row.initiator_id else relationship_row.invitee_id end;

      select max(m.created_at) into last_dominant_message_at
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=dominant_user_id;

      select count(*)::integer into submissive_messages_since_reply
      from public.chat_messages m
      where m.conversation_id=conversation_row.id
        and m.sender_id=auth.uid()
        and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);

      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;

  new.created_at:=clock_timestamp();
  return new;
end;
$$;
revoke all on function public.guard_chat_message_insert() from public,anon,authenticated;

comment on function public.guard_chat_message_insert() is
  'Enforces active relationship, chat eligibility, and the agreed message limit/silence. There is no chat-level STOP or HELP bypass.';
