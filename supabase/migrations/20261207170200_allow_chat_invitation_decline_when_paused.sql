-- A pending chat invitation must remain dismissible if its relationship is paused.
-- Acceptance still requires an active relationship; decline is allowed while paused.

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  relationship_row public.relationships%rowtype;
begin
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid()
       or new.status <> 'pending'
       or new.responded_at is not null
       or new.closed_at is not null
       or new.relationship_id is null
       or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an eligible participant and accepted relationship';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = new.relationship_id
      and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and new.recipient_id in (r.initiator_id,r.invitee_id)
      and new.recipient_id <> auth.uid();
    if not found then
      raise exception 'A chat invitation must belong to the selected active relationship';
    end if;
    return new;
  end if;

  if new.id <> old.id
     or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity and relationship are immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id or not public.can_chat_with(old.requester_id) then
      raise exception 'Only an eligible recipient can accept or decline a chat invitation';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = old.relationship_id
      and r.status in ('active','paused')
      and auth.uid() in (r.initiator_id,r.invitee_id)
      and old.requester_id in (r.initiator_id,r.invitee_id);
    if not found then
      raise exception 'The relationship is no longer available for this invitation';
    end if;
    if new.status = 'active' and relationship_row.status <> 'active' then
      raise exception 'A paused relationship cannot open a new chat';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then
      raise exception 'Only a participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;
