-- Bind every new chat to exactly one accepted DOMINUS relationship.
-- Legacy conversations are associated with the most recent matching relationship
-- where possible; conversations without a relationship remain legacy records.

alter table public.chat_conversations
  add column if not exists relationship_id uuid references public.relationships(id) on delete set null;

update public.chat_conversations c
set relationship_id = (
  select r.id
  from public.relationships r
  where (r.initiator_id = c.requester_id and r.invitee_id = c.recipient_id)
     or (r.initiator_id = c.recipient_id and r.invitee_id = c.requester_id)
  order by r.created_at desc
  limit 1
)
where c.relationship_id is null
  and exists (
    select 1
    from public.relationships r
    where (r.initiator_id = c.requester_id and r.invitee_id = c.recipient_id)
       or (r.initiator_id = c.recipient_id and r.invitee_id = c.requester_id)
  );

drop index if exists public.chat_one_open_conversation_per_pair;
create unique index if not exists chat_one_open_conversation_per_relationship
  on public.chat_conversations (relationship_id)
  where relationship_id is not null and status in ('pending','active');

create index if not exists chat_conversations_relationship_idx
  on public.chat_conversations (relationship_id, created_at desc);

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
      raise exception 'A chat invitation requires an eligible mutual match and an accepted relationship';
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
    raise exception 'Conversation identity is immutable';
  end if;

  if new.status = old.status then
    if new.responded_at is distinct from old.responded_at
       or new.closed_at is distinct from old.closed_at then
      raise exception 'Conversation timestamps are system-managed';
    end if;
    return new;
  end if;

  if old.status = 'pending' and new.status in ('active','declined') then
    if auth.uid() <> old.recipient_id then
      raise exception 'Only the recipient can accept or decline a chat invitation';
    end if;
    select * into relationship_row
    from public.relationships r
    where r.id = old.relationship_id and r.status = 'active'
      and auth.uid() in (r.initiator_id,r.invitee_id);
    if not found or not public.can_chat_with(old.requester_id) then
      raise exception 'Chat eligibility or relationship state has changed';
    end if;
    new.responded_at := now();
    if new.status = 'declined' then new.closed_at := now(); end if;
  elsif old.status = 'pending' and new.status = 'closed' then
    if auth.uid() <> old.requester_id then
      raise exception 'Only the requester can withdraw a pending invitation';
    end if;
    new.closed_at := now();
  elsif old.status = 'active' and new.status = 'closed' then
    if auth.uid() not in (old.requester_id, old.recipient_id) then
      raise exception 'Only a conversation participant can close the chat';
    end if;
    new.closed_at := now();
  else
    raise exception 'Invalid chat conversation state transition';
  end if;
  return new;
end;
$$;

drop policy if exists "participants read active chat messages" on public.chat_messages;
drop policy if exists "participants read active or closed chat messages" on public.chat_messages;
create policy "participants read active chat messages"
on public.chat_messages for select to authenticated
using (
  exists (
    select 1
    from public.chat_conversations c
    join public.relationships r on r.id = c.relationship_id
    where c.id = conversation_id
      and c.status in ('active','closed')
      and r.status in ('active','paused','ended')
      and (c.requester_id = auth.uid() or c.recipient_id = auth.uid())
      and public.can_chat_with(case when c.requester_id = auth.uid() then c.recipient_id else c.requester_id end)
  )
);

create or replace function public.close_chat_when_relationship_ended()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status is distinct from 'ended' and new.status = 'ended' then
    update public.chat_conversations c
       set status = 'closed',
           closed_at = now()
     where c.relationship_id = new.id
       and c.status in ('pending','active');
  end if;
  return new;
end;
$$;

revoke all on function public.close_chat_when_relationship_ended() from public, anon, authenticated;

comment on column public.chat_conversations.relationship_id is
  'The accepted DOMINUS relationship that owns this conversation. New conversations must reference an active relationship; legacy rows may be null.';
