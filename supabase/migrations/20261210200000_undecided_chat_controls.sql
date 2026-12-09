-- The Dominant can configure how many consecutive messages the Sub/Slave
-- may send and can temporarily pause their ability to write in chat.
alter table public.relationships
  add column if not exists submissive_message_limit smallint,
  add column if not exists submissive_silenced_until timestamptz;

alter table public.relationships
  add constraint relationships_submissive_message_limit_check
  check (submissive_message_limit is null or submissive_message_limit between 1 and 3)
  not valid;

create or replace function public.update_submissive_chat_controls(
  target_relationship_id uuid,
  target_message_limit smallint
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_message_limit is not null and target_message_limit not between 1 and 3 then
    raise exception 'Message limit must be unlimited or between one and three';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat controls';
  end if;

  update public.relationships
  set submissive_message_limit=target_message_limit
  where id=target_relationship_id
  returning * into rel;

  return jsonb_build_object(
    'submissive_message_limit',rel.submissive_message_limit,
    'submissive_silenced_until',rel.submissive_silenced_until
  );
end;
$$;

create or replace function public.set_submissive_chat_silence(
  target_relationship_id uuid,
  target_duration_minutes integer
)
returns timestamptz
language plpgsql
security definer
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
  silence_end timestamptz;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if target_duration_minutes is null or target_duration_minutes not between 0 and 1440 then
    raise exception 'Silence duration must be between zero and 1440 minutes';
  end if;

  select * into rel from public.relationships
  where id=target_relationship_id for update;
  if not found or rel.status<>'active'
     or not public.is_age_verified(rel.initiator_id)
     or not public.is_age_verified(rel.invitee_id)
     or not (
       (rel.initiator_id=auth.uid() and rel.initiator_relation_role='dominant')
       or (rel.invitee_id=auth.uid() and rel.invitee_relation_role='dominant')
       or (rel.initiator_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
       or (rel.invitee_id=auth.uid() and coalesce(rel.initiator_relation_role,'undefined')='undefined' and coalesce(rel.invitee_relation_role,'undefined')='undefined')
     ) then
    raise exception 'Only the assigned Top or a participant in an undecided relationship may set chat silence';
  end if;

  silence_end:=case when target_duration_minutes=0 then null
    else clock_timestamp()+make_interval(mins=>target_duration_minutes) end;
  update public.relationships
  set submissive_silenced_until=silence_end
  where id=target_relationship_id;

  return silence_end;
end;
$$;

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
  if new.sender_id <> auth.uid() then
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

revoke all on function public.update_submissive_chat_controls(uuid,smallint) from public,anon;
grant execute on function public.update_submissive_chat_controls(uuid,smallint) to authenticated;
revoke all on function public.set_submissive_chat_silence(uuid,integer) from public,anon;
grant execute on function public.set_submissive_chat_silence(uuid,integer) to authenticated;

comment on column public.relationships.submissive_message_limit is
  'Optional maximum number of consecutive Sub/Slave messages allowed before a Dominant reply; null means unlimited.';
comment on column public.relationships.submissive_silenced_until is
  'Timestamp until which the Sub/Slave is unable to send chat messages; only the assigned Dominant can change it.';
