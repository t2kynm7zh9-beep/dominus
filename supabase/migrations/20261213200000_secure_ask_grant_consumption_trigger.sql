-- The chat insert trigger consumes single-message ask grants internally.
-- Run it as a fixed-search_path definer so clients do not need direct UPDATE
-- permission on relationship_ask_requests.
CREATE OR REPLACE FUNCTION public.guard_chat_message_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  conversation_row public.chat_conversations%rowtype;
  relationship_row public.relationships%rowtype;
  other_user_id uuid;
  my_relationship_role text;
  dominant_user_id uuid;
  message_limit integer;
  base_message_limit integer;
  extra_messages integer:=0;
  lowered_limit integer;
  silence_until timestamptz;
  last_dominant_message_at timestamptz;
  submissive_messages_since_reply integer;
  settings jsonb;
  ask_grant public.relationship_ask_requests%rowtype;
begin
  if new.sender_id is distinct from auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c where c.id=new.conversation_id for update;
  if not found or conversation_row.status<>'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select * into relationship_row from public.relationships r
    where r.id=conversation_row.relationship_id and auth.uid() in (r.initiator_id,r.invitee_id)
      and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
      and conversation_row.recipient_id in (r.initiator_id,r.invitee_id)
    for update;
  if not found or relationship_row.status<>'active'
     or not public.can_access_relationship_content(relationship_row.id) then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id:=case when auth.uid()=conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  my_relationship_role:=case when auth.uid()=relationship_row.initiator_id then relationship_row.initiator_relation_role else relationship_row.invitee_relation_role end;

  if my_relationship_role in ('sub','slave') then
    silence_until:=relationship_row.submissive_silenced_until;
    if silence_until is not null and silence_until>clock_timestamp() then
      raise exception 'Chat is paused until %',silence_until;
    end if;

    settings:=public.current_relationship_control_settings(relationship_row.id);
    if coalesce((settings#>>'{ask_permission,enabled}')::boolean,false) then
      select * into ask_grant from public.relationship_ask_requests q
        where q.relationship_id=relationship_row.id and q.requester_id=auth.uid()
          and q.status='allowed' and q.grant_expires_at>clock_timestamp()
          and (q.grant_type='time_window' or q.messages_remaining>0)
        order by q.responded_at desc limit 1 for update;
      if not found then
        raise exception 'Anmod om tilladelse til at spørge, før du sender fri tekst';
      end if;
      if ask_grant.grant_type='single_message' then
        update public.relationship_ask_requests set status='consumed',messages_remaining=0 where id=ask_grant.id;
      end if;
    end if;

    base_message_limit:=relationship_row.submissive_message_limit;
    select coalesce(sum((a.action_config->>'count')::integer),0)::integer into extra_messages
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='extra_messages' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    select min((a.action_config->>'limit')::integer) into lowered_limit
      from public.relationship_point_actions a
      where a.relationship_id=relationship_row.id and a.subject_id=auth.uid()
        and a.action_code='lower_message_limit' and a.revoked_at is null
        and a.paused_at is null and a.expires_at>clock_timestamp();
    message_limit:=case when base_message_limit is null then null else base_message_limit+extra_messages end;
    if lowered_limit is not null then message_limit:=least(coalesce(message_limit,lowered_limit),lowered_limit); end if;
    if message_limit is not null then
      dominant_user_id:=case when relationship_row.initiator_relation_role='dominant' then relationship_row.initiator_id else relationship_row.invitee_id end;
      select max(m.created_at) into last_dominant_message_at from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=dominant_user_id;
      select count(*)::integer into submissive_messages_since_reply from public.chat_messages m
        where m.conversation_id=conversation_row.id and m.sender_id=auth.uid()
          and (last_dominant_message_at is null or m.created_at>last_dominant_message_at);
      if submissive_messages_since_reply>=message_limit then
        raise exception 'You have reached the consecutive message limit. Wait for the Dominant to reply.';
      end if;
    end if;
  end if;
  new.created_at:=clock_timestamp();
  return new;
end;
$function$;

revoke all on function public.guard_chat_message_insert() from public, anon, authenticated;
