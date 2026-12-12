-- Every mutually accepted DOMINUS relationship gets its own open chat.
-- The invitation is the relationship itself; no second chat-acceptance step.
create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  rel public.relationships%rowtype;
begin
  if tg_op='INSERT' and current_user='postgres' and new.status='active' then
    select * into rel from public.relationships
    where id=new.relationship_id and status='active'
      and new.requester_id=initiator_id and new.recipient_id=invitee_id;
    if not found or new.responded_at is null or new.closed_at is not null then
      raise exception 'Automatic chat creation requires an active accepted relationship';
    end if;
    return new;
  end if;

  if tg_op='UPDATE' and new.status='closed' and current_user='postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op='INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or new.relationship_id is null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an eligible mutual match and an accepted relationship';
    end if;
    select * into rel
    from public.relationships r
    where r.id=new.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.recipient_id in (r.initiator_id,r.invitee_id)
      and new.recipient_id<>auth.uid();
    if not found then raise exception 'A chat invitation must belong to the selected active relationship'; end if;
    return new;
  end if;

  if new.id<>old.id or new.requester_id<>old.requester_id
     or new.recipient_id<>old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at<>old.created_at then
    raise exception 'Conversation identity is immutable';
  end if;
  if new.status=old.status then
    if new.responded_at is distinct from old.responded_at or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status='pending' and new.status in ('active','declined') then
    if auth.uid()<>old.recipient_id then raise exception 'Only the recipient can accept or decline a chat invitation'; end if;
    select * into rel from public.relationships r where r.id=old.relationship_id and r.status='active'
      and auth.uid() in (r.initiator_id,r.invitee_id);
    if not found or not public.can_chat_with(old.requester_id) then raise exception 'Chat eligibility or relationship state has changed'; end if;
    new.responded_at:=now();
    if new.status='declined' then new.closed_at:=now(); end if;
  elsif old.status='pending' and new.status='closed' then
    if auth.uid()<>old.requester_id then raise exception 'Only the requester can withdraw a pending invitation'; end if;
    new.closed_at:=now();
  elsif old.status='active' and new.status='closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then raise exception 'Only a conversation participant can close the chat'; end if;
    new.closed_at:=now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create or replace function public.open_chat_when_relationship_activated()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.status='active'
     and (tg_op='INSERT' or old.status is distinct from 'active') then
    insert into public.chat_conversations(
      requester_id,recipient_id,relationship_id,status,responded_at
    ) values (
      new.initiator_id,new.invitee_id,new.id,'active',now()
    )
    on conflict (relationship_id)
      where relationship_id is not null and status in ('pending','active')
      do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.open_chat_when_relationship_activated() from public,anon,authenticated;
drop trigger if exists open_chat_after_relationship_activated on public.relationships;
create trigger open_chat_after_relationship_activated
after insert or update of status on public.relationships
for each row
when (new.status='active')
execute function public.open_chat_when_relationship_activated();

-- A newly proposed ruleset is announced in the relationship's existing chat.
create or replace function public.notify_ruleset_proposal_in_chat()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  conversation_id uuid;
  mode_label text;
begin
  if new.status='proposed' and (tg_op='INSERT' or old.status is distinct from 'proposed') then
    select id into conversation_id
    from public.chat_conversations
    where relationship_id=new.relationship_id and status='active'
    order by created_at desc limit 1;

    if conversation_id is not null then
      mode_label:=case when new.mode='remote' then 'Remote' else 'fysisk' end;
      insert into public.chat_messages(conversation_id,sender_id,body)
      values(
        conversation_id,
        new.created_by,
        'Din herskerinde har lavet et regelsæt, der kræver din opmærksomhed. Se mere under Regelsæt ('||mode_label||'). Du kan gennemgå og acceptere eller afslå forslaget.'
      );
    end if;
  end if;
  return new;
end;
$$;

revoke all on function public.notify_ruleset_proposal_in_chat() from public,anon,authenticated;
drop trigger if exists notify_ruleset_proposal_in_chat on public.relationship_rulesets;
create trigger notify_ruleset_proposal_in_chat
after insert or update of status on public.relationship_rulesets
for each row
when (new.status='proposed')
execute function public.notify_ruleset_proposal_in_chat();

comment on function public.open_chat_when_relationship_activated() is
  'Creates the relationship-scoped chat as soon as both participants accept the relationship and its role pairing.';
comment on function public.notify_ruleset_proposal_in_chat() is
  'Notifies the ruleset recipient in their relationship chat when a new ruleset proposal is submitted.';
