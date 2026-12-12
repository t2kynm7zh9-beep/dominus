-- Scope new CONNECT conversations to one accepted DOMINUS relationship.
-- Existing pair chats remain readable as legacy records; all new invitations
-- must reference an active relationship between the two matched adults.

alter table public.chat_conversations
  add column if not exists relationship_id uuid
  references public.relationships(id) on delete set null;

drop index if exists public.chat_one_open_conversation_per_pair;

create unique index if not exists chat_one_open_conversation_per_relationship
  on public.chat_conversations (relationship_id)
  where relationship_id is not null and status in ('pending','active');

create unique index if not exists chat_one_open_legacy_conversation_per_pair
  on public.chat_conversations (
    least(requester_id, recipient_id),
    greatest(requester_id, recipient_id)
  )
  where relationship_id is null and status in ('pending','active');

create index if not exists chat_conversations_relationship_idx
  on public.chat_conversations (relationship_id, created_at desc);

create or replace function public.guard_chat_conversation_state()
returns trigger
language plpgsql
set search_path = ''
as $$
declare rel public.relationships%rowtype;
begin
  if tg_op = 'UPDATE' and new.status = 'closed' and current_user = 'postgres' then
    new.closed_at := coalesce(new.closed_at, now());
    return new;
  end if;

  if tg_op = 'INSERT' then
    if new.requester_id <> auth.uid() or new.status <> 'pending'
       or new.responded_at is not null or new.closed_at is not null
       or new.relationship_id is null or not public.can_chat_with(new.recipient_id) then
      raise exception 'A chat invitation requires an active relationship and mutual match';
    end if;
    select * into rel from public.relationships r
     where r.id = new.relationship_id and r.status = 'active'
       and auth.uid() in (r.initiator_id,r.invitee_id)
       and new.recipient_id in (r.initiator_id,r.invitee_id)
       and auth.uid() <> new.recipient_id;
    if not found then raise exception 'The selected active relationship does not belong to both chat participants'; end if;
    return new;
  end if;

  if new.id <> old.id or new.requester_id <> old.requester_id
     or new.recipient_id <> old.recipient_id
     or new.relationship_id is distinct from old.relationship_id
     or new.created_at <> old.created_at then
    raise exception 'Conversation identity and relationship are immutable';
  end if;
  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;
  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id or not public.can_chat_with(old.requester_id) then
      raise exception 'Only an eligible recipient can accept or decline a chat invitation';
    end if;
    select * into rel from public.relationships r
     where r.id = old.relationship_id and r.status = 'active'
       and auth.uid() in (r.initiator_id,r.invitee_id)
       and old.requester_id in (r.initiator_id,r.invitee_id);
    if not found then raise exception 'The relationship is no longer active'; end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then raise exception 'Only the requester can withdraw a pending invitation'; end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id,old.recipient_id) then raise exception 'Only a participant can close the chat'; end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c set status = 'closed', closed_at = now()
     where c.relationship_id = new.id and c.status in ('pending','active');
  end if;
  return new;
end;
$$;

create or replace function public.guard_chat_message_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  conversation_row public.chat_conversations%rowtype;
  other_user_id uuid;
  relationship_status text;
begin
  if new.sender_id <> auth.uid() then raise exception 'Messages must be sent by the authenticated participant'; end if;
  select * into conversation_row from public.chat_conversations c
   where c.id = new.conversation_id for update;
  if not found or conversation_row.status <> 'active'
     or auth.uid() not in (conversation_row.requester_id,conversation_row.recipient_id) then
    raise exception 'An active chat conversation is required';
  end if;
  select r.status into relationship_status from public.relationships r
   where r.id = conversation_row.relationship_id
     and auth.uid() in (r.initiator_id,r.invitee_id)
     and conversation_row.requester_id in (r.initiator_id,r.invitee_id)
     and conversation_row.recipient_id in (r.initiator_id,r.invitee_id);
  if relationship_status is distinct from 'active' then
    raise exception 'The relationship must be active to send messages';
  end if;
  other_user_id := case when auth.uid() = conversation_row.requester_id then conversation_row.recipient_id else conversation_row.requester_id end;
  if not public.can_chat_with(other_user_id) then raise exception 'Chat eligibility or consent changed'; end if;
  new.created_at := now();
  return new;
end;
$$;

drop policy if exists "participants read active chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1 from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id and c.status in ('active','closed')
      and r.status in ('active','paused','ended')
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

drop policy if exists "participants send messages in active chats" on public.chat_messages;
create policy "participants send messages in active chats"
on public.chat_messages for insert to authenticated
with check (
  sender_id = auth.uid() and exists (
    select 1 from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id and c.status = 'active' and r.status = 'active'
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

comment on column public.chat_conversations.relationship_id is
  'DOMINUS relationship that owns this conversation. Null only for legacy pair chats created before relationship-scoped chat.';
