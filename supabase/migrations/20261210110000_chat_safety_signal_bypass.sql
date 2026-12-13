-- Emergency communication must remain available even when the Top has
-- configured a temporary chat silence or consecutive-message limit.
-- STOP also stops every accepted Roulette activity in the relationship.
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
  is_safety_signal boolean;
begin
  if new.sender_id is distinct from auth.uid() then
    raise exception 'Messages must be sent by the authenticated participant';
  end if;

  is_safety_signal := upper(btrim(new.body)) in (
    '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
  );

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

  if not found or (
    relationship_row.status<>'active'
    and not (is_safety_signal and relationship_row.status='paused')
  ) then
    raise exception 'The relationship must be active to send messages';
  end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id
    then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if not is_safety_signal and my_relationship_role in ('sub','slave') then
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

create or replace function public.send_chat_safety_signal(
  target_conversation_id uuid,
  target_signal text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  signal_body text;
  new_message_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_signal not in ('stop','help') then
    raise exception 'Unsupported safety signal';
  end if;

  select * into conversation_row
  from public.chat_conversations c
  where c.id=target_conversation_id and c.status='active'
    and auth.uid() in (c.requester_id,c.recipient_id)
  for update;
  if not found then raise exception 'An active relationship chat is required'; end if;

  select * into relationship_row
  from public.relationships r
  where r.id=conversation_row.relationship_id
    and r.status in ('active','paused')
    and auth.uid() in (r.initiator_id,r.invitee_id)
  for update;
  if not found then raise exception 'The relationship is not available for a safety signal'; end if;

  other_user_id:=case when auth.uid()=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then
    raise exception 'Chat eligibility or consent changed';
  end if;

  signal_body:=case when target_signal='stop'
    then '[SIKKERHEDSSIGNAL: STOP]' else '[SIKKERHEDSSIGNAL: HELP]' end;

  if target_signal='stop' then
    update public.roulette_sessions
    set status='stopped',resolved_at=now()
    where relationship_id=relationship_row.id and status='accepted';
  end if;

  insert into public.chat_messages(conversation_id,sender_id,body)
  values(target_conversation_id,auth.uid(),signal_body)
  returning id into new_message_id;
  return new_message_id;
end;
$$;
revoke all on function public.send_chat_safety_signal(uuid,text) from public,anon;
grant execute on function public.send_chat_safety_signal(uuid,text) to authenticated;

create or replace function public.notify_chat_safety_signal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  recipient uuid;
  signal_kind text;
begin
  if upper(btrim(new.body)) not in (
    '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
  ) then return new; end if;
  select * into conversation_row from public.chat_conversations
    where id=new.conversation_id;
  if not found or new.sender_id not in (conversation_row.requester_id,conversation_row.recipient_id) then
    return new;
  end if;
  recipient:=case when new.sender_id=conversation_row.requester_id
    then conversation_row.recipient_id else conversation_row.requester_id end;
  signal_kind:=case when upper(btrim(new.body))='[SIKKERHEDSSIGNAL: STOP]' then 'STOP' else 'HJÆLP' end;
  perform public.enqueue_notification(
    recipient,new.sender_id,conversation_row.relationship_id,conversation_row.id,
    'safety_signal','Sikkerhedssignal: '||signal_kind,
    case when signal_kind='STOP'
      then 'Din relation har sendt STOP. Stop alle aktiviteter med det samme og kontakt personen.'
      else 'Din relation beder om hjælp. Kontakt personen og afklar, hvad der er brug for.' end,
    'connect','chat_messages',new.id,'safety-signal:'||new.id::text
  );
  return new;
end;
$$;
drop trigger if exists notify_chat_safety_signal on public.chat_messages;
create trigger notify_chat_safety_signal
after insert on public.chat_messages
for each row when (upper(btrim(new.body)) in (
  '[SIKKERHEDSSIGNAL: STOP]','[SIKKERHEDSSIGNAL: HELP]'
))
execute function public.notify_chat_safety_signal();
revoke all on function public.notify_chat_safety_signal() from public,anon,authenticated;

comment on function public.send_chat_safety_signal(uuid,text) is
  'Sends a fixed STOP or HELP signal independent of chat silence/message limits. STOP immediately stops accepted Roulette activities in the relationship.';
